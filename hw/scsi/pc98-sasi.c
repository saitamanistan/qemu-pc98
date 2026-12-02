/*
 * NEC PC-98 SASI hard-disk host adapter
 * Copyright (C) 2026 Awe Morris
 *
 * The board is the PC-98 C-Bus SASI interface for 256-byte-sector hard
 * disks: two I/O ports (0x80/0x82), DMA channel 0, IRQ 9 and an option
 * ROM window at D0000h.  SASI predates the 512-byte-sector ATA/SCSI
 * world, and QEMU's SCSI disk model cannot present 256-byte logical
 * blocks, so the transfer engine (added with the port model) reads and
 * writes the backends directly at byte offsets instead of going
 * through a SCSI bus.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

#include "qemu/osdep.h"
#include "qemu/datadir.h"
#include "qemu/error-report.h"
#include "qapi/error.h"
#include "hw/core/loader.h"
#include "hw/core/qdev-properties.h"
#include "hw/core/qdev-properties-system.h"
#include "hw/core/irq.h"
#include "hw/i386/pc98.h"
#include "hw/isa/isa.h"
#include "hw/scsi/pc98-sasi.h"
#include "system/block-backend.h"
#include "system/memory.h"
#include "migration/vmstate.h"

#define PC98_SASI_ROM_BASE     0x0d0000
#define PC98_SASI_ROM_SIZE     0x2000 /* D2000h is the -92 SCSI window */
#define PC98_SASI_BOOT_ENTRY   0x0015
#define PC98_SASI_DEFAULT_ROM  "pc98sasi.bin"
#define PC98_SASI_LEGACY_ROM   "sasi.rom"
#define PC98_SASI_UNITS        2

/* Geometry properties describe one unit; the ROM derives the rest. */
#define PC98_SASI_MEDIATYPE_AUTO 0xff

typedef struct Pc98SasiUnit {
    BlockBackend *blk;
    uint32_t cylinders;
    uint32_t heads;
    uint32_t sectors;
    /* Standard-table index override, or PC98_SASI_MEDIATYPE_AUTO. */
    uint8_t mediatype;
} Pc98SasiUnit;

typedef struct Pc98SasiState {
    ISADevice parent_obj;

    MemoryRegion rom;
    qemu_irq irq;
    uint32_t irq_num;

    Pc98SasiUnit unit[PC98_SASI_UNITS];

    char *romfile;
    bool bios_boot;
    Pc98MemState *mem;
    bool rom_mapped;
} Pc98SasiState;

OBJECT_DECLARE_SIMPLE_TYPE(Pc98SasiState, PC98_SASI)

/*
 * The memory controller of the one PC-98 machine, published by pc98.c
 * during machine init (see pc98-sasi.h).  Read at realise time.
 */
static Pc98MemState *pc98_sasi_mem;

void pc98_sasi_set_mem(Pc98MemState *mem)
{
    pc98_sasi_mem = mem;
}

static void pc98_sasi_load_rom(Pc98SasiState *s, Error **errp)
{
    char *path = NULL;
    int size;

    if (s->romfile && s->romfile[0]) {
        path = qemu_find_file(QEMU_FILE_TYPE_BIOS, s->romfile);
    }
    if (!path && (!s->romfile ||
                  !strcmp(s->romfile, PC98_SASI_DEFAULT_ROM))) {
        path = qemu_find_file(QEMU_FILE_TYPE_BIOS, PC98_SASI_LEGACY_ROM);
    }
    if (!path) {
        warn_report("pc98-sasi: option ROM '%s' not found; "
                    "the controller remains available to OS drivers",
                    s->romfile ?: PC98_SASI_DEFAULT_ROM);
        return;
    }

    memory_region_init_rom(&s->rom, OBJECT(s), "pc98-sasi.rom",
                           PC98_SASI_ROM_SIZE, errp);
    if (*errp) {
        g_free(path);
        return;
    }
    size = load_image_size(path, memory_region_get_ram_ptr(&s->rom),
                           PC98_SASI_ROM_SIZE);
    if (size < 0) {
        error_setg(errp, "pc98-sasi: could not load option ROM '%s'", path);
        g_free(path);
        return;
    }
    if (size < PC98_SASI_ROM_SIZE) {
        memset((uint8_t *)memory_region_get_ram_ptr(&s->rom) + size, 0xff,
               PC98_SASI_ROM_SIZE - size);
    }
    if (!s->bios_boot && size >= PC98_SASI_BOOT_ENTRY + 3) {
        uint8_t *rom = memory_region_get_ram_ptr(&s->rom);

        /*
         * The PC-98 C-Bus ROM ABI uses independent three-byte entries.
         * Entry 15h is the disk boot hook; entry 18h provides the BIOS
         * services.  Disable only boot probing so an IDE system disk
         * can start while retaining those services.
         */
        rom[PC98_SASI_BOOT_ENTRY] = 0xcb;      /* RETF */
        rom[PC98_SASI_BOOT_ENTRY + 1] = 0x90;
        rom[PC98_SASI_BOOT_ENTRY + 2] = 0x90;
    }
    pc98_mem_register_cbus_rom(s->mem, &s->rom, PC98_SASI_ROM_BASE);
    s->rom_mapped = true;
    g_free(path);
}

static void pc98_sasi_reset(DeviceState *dev)
{
    Pc98SasiState *s = PC98_SASI(dev);

    qemu_set_irq(s->irq, 0);
}

static const VMStateDescription vmstate_pc98_sasi = {
    .name = "pc98-sasi",
    .version_id = 1,
    .minimum_version_id = 1,
    .fields = (const VMStateField[]) {
        VMSTATE_END_OF_LIST()
    }
};

static void pc98_sasi_realize(DeviceState *dev, Error **errp)
{
    Pc98SasiState *s = PC98_SASI(dev);
    ISADevice *isa = ISA_DEVICE(dev);

    if (!pc98_sasi_mem) {
        error_setg(errp, "pc98-sasi: PC-98 memory controller not available");
        return;
    }
    s->mem = pc98_sasi_mem;
    s->irq = isa_get_irq(isa, s->irq_num);
    pc98_sasi_load_rom(s, errp);
}

static void pc98_sasi_unrealize(DeviceState *dev)
{
    Pc98SasiState *s = PC98_SASI(dev);

    if (s->rom_mapped) {
        /*
         * PC-98 machines are not hot-unpluggable.  The memory controller
         * owns the registration for the machine lifetime.
         */
        memory_region_set_enabled(&s->rom, false);
    }
}

static const Property pc98_sasi_properties[] = {
    DEFINE_PROP_STRING("romfile", Pc98SasiState, romfile),
    DEFINE_PROP_BOOL("bios-boot", Pc98SasiState, bios_boot, true),
    DEFINE_PROP_UINT32("irq", Pc98SasiState, irq_num, 9),
    DEFINE_PROP_DRIVE("drive0", Pc98SasiState, unit[0].blk),
    DEFINE_PROP_DRIVE("drive1", Pc98SasiState, unit[1].blk),
    DEFINE_PROP_UINT32("cylinders0", Pc98SasiState, unit[0].cylinders, 0),
    DEFINE_PROP_UINT32("heads0", Pc98SasiState, unit[0].heads, 0),
    DEFINE_PROP_UINT32("sectors0", Pc98SasiState, unit[0].sectors, 0),
    DEFINE_PROP_UINT8("mediatype0", Pc98SasiState, unit[0].mediatype,
                      PC98_SASI_MEDIATYPE_AUTO),
    DEFINE_PROP_UINT32("cylinders1", Pc98SasiState, unit[1].cylinders, 0),
    DEFINE_PROP_UINT32("heads1", Pc98SasiState, unit[1].heads, 0),
    DEFINE_PROP_UINT32("sectors1", Pc98SasiState, unit[1].sectors, 0),
    DEFINE_PROP_UINT8("mediatype1", Pc98SasiState, unit[1].mediatype,
                      PC98_SASI_MEDIATYPE_AUTO),
};

static void pc98_sasi_initfn(Object *obj)
{
    Pc98SasiState *s = PC98_SASI(obj);

    s->romfile = g_strdup(PC98_SASI_DEFAULT_ROM);
}

static void pc98_sasi_class_init(ObjectClass *klass, const void *data)
{
    DeviceClass *dc = DEVICE_CLASS(klass);

    dc->realize = pc98_sasi_realize;
    dc->unrealize = pc98_sasi_unrealize;
    dc->vmsd = &vmstate_pc98_sasi;
    device_class_set_legacy_reset(dc, pc98_sasi_reset);
    device_class_set_props(dc, pc98_sasi_properties);
    set_bit(DEVICE_CATEGORY_STORAGE, dc->categories);
}

static const TypeInfo pc98_sasi_info = {
    .name = TYPE_PC98_SASI,
    .parent = TYPE_ISA_DEVICE,
    .instance_size = sizeof(Pc98SasiState),
    .instance_init = pc98_sasi_initfn,
    .class_init = pc98_sasi_class_init,
};

static void pc98_sasi_register_types(void)
{
    type_register_static(&pc98_sasi_info);
}

type_init(pc98_sasi_register_types)
