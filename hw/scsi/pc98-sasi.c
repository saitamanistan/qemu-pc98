/*
 * NEC PC-98 SASI hard-disk host adapter
 * Copyright (C) 2026 Awe Morris
 *
 * The board is the PC-98 C-Bus SASI interface for 256-byte-sector hard
 * disks: two I/O ports (0x80/0x82), DMA channel 0, IRQ 9 and an option
 * ROM window at D0000h.  SASI predates the 512-byte-sector ATA/SCSI
 * world, and QEMU\x27s SCSI disk model cannot present 256-byte logical
 * blocks, so the transfer engine reads and writes the backends directly
 * at byte offsets instead of going through a SCSI bus.
 *
 * The port model follows the bus-phase behaviour of the reference
 * board: port 0x80 carries selection, command, data, status and sense
 * bytes, port 0x82 carries the output control register on writes and
 * the bus status / drive-type switches on reads.  The command set is
 * the six-byte group of the early SASI disks: test unit ready,
 * recalibrate, request sense, format drive/track, read, write, seek
 * and the vendor command 0xC2 whose parameter block the initiator
 * clocks out after the command phase.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

#include "qemu/osdep.h"
#include "qemu/datadir.h"
#include "qemu/error-report.h"
#include "qemu/timer.h"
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
#define PC98_SASI_BLOCK_SIZE   256
#define PC98_SASI_DMA_CHANNEL  0

/* Delay between the last data byte and the status phase. */
#define PC98_SASI_STAT_DELAY_NS 100000

/* Geometry properties describe one unit; the ROM derives the rest. */
#define PC98_SASI_MEDIATYPE_AUTO 0xff

/* Bus phases, in the order the reference firmware walks them. */
enum Pc98SasiPhase {
    SASI_PHASE_FREE = 0,
    SASI_PHASE_CMD,
    SASI_PHASE_C2,
    SASI_PHASE_SENSE,
    SASI_PHASE_READ,
    SASI_PHASE_WRITE,
    SASI_PHASE_STAT,
    SASI_PHASE_MSG,
};

/* Output control register (port 82h, write). */
enum {
    SASI_OCR_INTE  = 0x01,
    SASI_OCR_DMAE  = 0x02,
    SASI_OCR_RST   = 0x08,
    SASI_OCR_SEL   = 0x20,
    SASI_OCR_NRDSW = 0x40,
    SASI_OCR_CHEN  = 0x80,
};

/* Bus status register (port 82h, read, NRDSW set). */
enum {
    SASI_ISR_INT = 0x01,
    SASI_ISR_IO  = 0x04,
    SASI_ISR_CD  = 0x08,
    SASI_ISR_MSG = 0x10,
    SASI_ISR_BSY = 0x20,
    SASI_ISR_ACK = 0x40,
    SASI_ISR_REQ = 0x80,
};

/* Status byte values and sense error codes. */
enum {
    SASI_STAT_GOOD       = 0x00,
    SASI_STAT_CHECK      = 0x02,
    SASI_ERROR_NONE      = 0x00,
    SASI_ERROR_COMMAND   = 0x0f,
    SASI_ERROR_NO_DRIVE  = 0x7f,
};

/*
 * Standard drive table: every entry has 33 sectors of 256 bytes per
 * track; the index is the media type the board\x27s DIP switches report
 * and the ROM\x27s geometry table is keyed by.
 */
static const struct {
    uint32_t heads;
    uint32_t cylinders;
} pc98_sasi_drive_table[] = {
    { 4, 153 }, { 4, 310 }, { 6, 310 }, { 8, 310 },
    { 4, 615 }, { 6, 615 }, { 8, 615 },
};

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
    PortioList portio;
    qemu_irq irq;
    uint32_t irq_num;
    IsaDma *dma;
    QEMUTimer *stat_timer;

    Pc98SasiUnit unit[PC98_SASI_UNITS];

    /* Phase machine */
    uint8_t phase;
    uint8_t ocr;
    uint8_t cmd[6];
    uint32_t cmdpos;
    uint32_t c2pos;
    uint8_t sense[4];
    uint32_t sensepos;
    uint8_t error;
    uint8_t stat;
    uint8_t isr_int;
    uint8_t cur_unit;
    uint32_t sector;      /* current command LBA, reported by sense */
    uint32_t blocks_left;
    uint8_t buf[PC98_SASI_BLOCK_SIZE];
    uint32_t buf_pos;
    bool dma_active;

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

static bool pc98_sasi_unit_present(Pc98SasiState *s, int unit)
{
    return s->unit[unit].blk != NULL;
}

/* Total 256-byte blocks, or -1 when the geometry is not declared. */
static int64_t pc98_sasi_unit_blocks(Pc98SasiState *s, int unit)
{
    Pc98SasiUnit *u = &s->unit[unit];

    if (u->cylinders && u->heads && u->sectors) {
        return (int64_t)u->cylinders * u->heads * u->sectors;
    }
    return -1;
}

static uint8_t pc98_sasi_unit_mediatype(Pc98SasiState *s, int unit)
{
    Pc98SasiUnit *u = &s->unit[unit];
    int i;

    if (!pc98_sasi_unit_present(s, unit)) {
        return 7; /* DIP pattern for an empty unit */
    }
    if (u->mediatype != PC98_SASI_MEDIATYPE_AUTO) {
        return u->mediatype & 7;
    }
    for (i = 0; i < (int)ARRAY_SIZE(pc98_sasi_drive_table); i++) {
        if (u->heads == pc98_sasi_drive_table[i].heads &&
            u->cylinders == pc98_sasi_drive_table[i].cylinders &&
            u->sectors == 33) {
            return i;
        }
    }
    /*
     * Non-standard cylinder count with a standard head/sector layout:
     * report the smallest standard type with the same head count whose
     * cylinder count covers the unit (the largest such type when the
     * unit is bigger than every entry).  CHS-to-LBA translation in the
     * ROM depends only on heads and sectors, so it stays exact, and
     * this device's own block-range check still bounds transfers by
     * the declared geometry.  Without this fallback the ROM sees the
     * type-7 pattern and refuses all CHS transfers, so disks whose
     * geometry is not in the standard table cannot boot even though
     * their layout is fully standard.
     */
    if (u->sectors == 33) {
        int best = -1;

        /* Smallest entry with this head count covering the unit. */
        for (i = 0; i < (int)ARRAY_SIZE(pc98_sasi_drive_table); i++) {
            if (u->heads != pc98_sasi_drive_table[i].heads) {
                continue;
            }
            if (pc98_sasi_drive_table[i].cylinders >= u->cylinders &&
                (best < 0 ||
                 pc98_sasi_drive_table[i].cylinders <
                     pc98_sasi_drive_table[best].cylinders)) {
                best = i;
            }
        }
        if (best < 0) {
            /* Larger than every entry: largest for this head count. */
            for (i = 0; i < (int)ARRAY_SIZE(pc98_sasi_drive_table); i++) {
                if (u->heads != pc98_sasi_drive_table[i].heads) {
                    continue;
                }
                if (best < 0 ||
                    pc98_sasi_drive_table[i].cylinders >
                        pc98_sasi_drive_table[best].cylinders) {
                    best = i;
                }
            }
        }
        if (best >= 0) {
            return best;
        }
    }
    return 7;
}

static bool pc98_sasi_blk_read(Pc98SasiState *s, int unit, uint32_t lba,
                               uint8_t *buf)
{
    Pc98SasiUnit *u = &s->unit[unit];
    int64_t blocks = pc98_sasi_unit_blocks(s, unit);

    if (!u->blk || (blocks >= 0 && lba >= blocks)) {
        return false;
    }
    return blk_pread(u->blk, (int64_t)lba * PC98_SASI_BLOCK_SIZE,
                     PC98_SASI_BLOCK_SIZE, buf, 0) == 0;
}

static bool pc98_sasi_blk_write(Pc98SasiState *s, int unit, uint32_t lba,
                                const uint8_t *buf)
{
    Pc98SasiUnit *u = &s->unit[unit];
    int64_t blocks = pc98_sasi_unit_blocks(s, unit);

    if (!u->blk || (blocks >= 0 && lba >= blocks)) {
        return false;
    }
    return blk_pwrite(u->blk, (int64_t)lba * PC98_SASI_BLOCK_SIZE,
                      PC98_SASI_BLOCK_SIZE, buf, 0) == 0;
}

static void pc98_sasi_update_irq(Pc98SasiState *s)
{
    qemu_set_irq(s->irq, (s->isr_int && (s->ocr & SASI_OCR_INTE)) ? 1 : 0);
}

static void pc98_sasi_dma_release(Pc98SasiState *s)
{
    if (s->dma_active) {
        IsaDmaClass *dc = ISADMA_GET_CLASS(s->dma);

        dc->release_DREQ(s->dma, PC98_SASI_DMA_CHANNEL);
        s->dma_active = false;
    }
}

/*
 * The DMA channel serves one board at a time.  The -92 SCSI board
 * registers its handler for channel 0 at realise and the controller
 * keeps only the latest registration, so claim the channel again at
 * the start of every DMA data phase instead of at realise.
 */
static int pc98_sasi_dma_transfer(void *opaque, int nchan,
                                  int dma_pos, int dma_len);

static void pc98_sasi_update_dma(Pc98SasiState *s)
{
    bool want = (s->ocr & SASI_OCR_DMAE) &&
                (s->phase == SASI_PHASE_READ || s->phase == SASI_PHASE_WRITE);

    if (want && !s->dma_active && s->dma) {
        IsaDmaClass *dc = ISADMA_GET_CLASS(s->dma);

        dc->register_channel(s->dma, PC98_SASI_DMA_CHANNEL,
                             pc98_sasi_dma_transfer, s);
        s->dma_active = true;
        dc->hold_DREQ(s->dma, PC98_SASI_DMA_CHANNEL);
        dc->schedule(s->dma);
    } else if (!want) {
        pc98_sasi_dma_release(s);
    }
}

static void pc98_sasi_stat_timer(void *opaque)
{
    Pc98SasiState *s = opaque;

    s->phase = SASI_PHASE_STAT;
    s->isr_int = SASI_ISR_INT;
    pc98_sasi_update_irq(s);
    pc98_sasi_update_dma(s);
}

/* Latch the completion error and schedule the status phase. */
static void pc98_sasi_set_status(Pc98SasiState *s, uint8_t error)
{
    s->error = error;
    timer_mod(s->stat_timer, qemu_clock_get_ns(QEMU_CLOCK_VIRTUAL) +
              PC98_SASI_STAT_DELAY_NS);
}

/*
 * One 256-byte block of a read or write command has been transferred.
 * Advance to the next block, or complete the command.
 */
static void pc98_sasi_block_done(Pc98SasiState *s)
{
    s->buf_pos = 0;
    if (--s->blocks_left == 0) {
        pc98_sasi_dma_release(s);
        pc98_sasi_set_status(s, SASI_ERROR_NONE);
        return;
    }
    s->sector++;
    if (s->phase == SASI_PHASE_READ &&
        !pc98_sasi_blk_read(s, s->cur_unit, s->sector, s->buf)) {
        pc98_sasi_dma_release(s);
        pc98_sasi_set_status(s, SASI_ERROR_COMMAND);
    }
}

static uint8_t pc98_sasi_data_read(Pc98SasiState *s)
{
    uint8_t ret = s->buf[s->buf_pos];

    if (++s->buf_pos >= PC98_SASI_BLOCK_SIZE) {
        pc98_sasi_block_done(s);
    }
    return ret;
}

static void pc98_sasi_data_write(Pc98SasiState *s, uint8_t val)
{
    s->buf[s->buf_pos] = val;
    if (++s->buf_pos >= PC98_SASI_BLOCK_SIZE) {
        if (!pc98_sasi_blk_write(s, s->cur_unit, s->sector, s->buf)) {
            pc98_sasi_dma_release(s);
            pc98_sasi_set_status(s, SASI_ERROR_COMMAND);
            return;
        }
        pc98_sasi_block_done(s);
    }
}

static int pc98_sasi_dma_transfer(void *opaque, int nchan,
                                  int dma_pos, int dma_len)
{
    Pc98SasiState *s = opaque;
    IsaDmaClass *dc = ISADMA_GET_CLASS(s->dma);

    if (!s->dma_active ||
        (s->phase != SASI_PHASE_READ && s->phase != SASI_PHASE_WRITE)) {
        return dma_pos;
    }
    while (dma_pos < dma_len && s->blocks_left > 0) {
        int count = MIN(dma_len - dma_pos,
                        (int)(PC98_SASI_BLOCK_SIZE - s->buf_pos));

        if (s->phase == SASI_PHASE_READ) {
            dc->write_memory(s->dma, nchan, s->buf + s->buf_pos,
                             dma_pos, count);
            dma_pos += count;
            s->buf_pos += count;
            if (s->buf_pos >= PC98_SASI_BLOCK_SIZE) {
                pc98_sasi_block_done(s);
            }
        } else {
            dc->read_memory(s->dma, nchan, s->buf + s->buf_pos,
                            dma_pos, count);
            dma_pos += count;
            s->buf_pos += count;
            if (s->buf_pos >= PC98_SASI_BLOCK_SIZE) {
                if (!pc98_sasi_blk_write(s, s->cur_unit, s->sector, s->buf)) {
                    pc98_sasi_dma_release(s);
                    pc98_sasi_set_status(s, SASI_ERROR_COMMAND);
                    break;
                }
                pc98_sasi_block_done(s);
            }
        }
        if (s->phase != SASI_PHASE_READ && s->phase != SASI_PHASE_WRITE) {
            break;
        }
    }
    return dma_pos;
}

static bool pc98_sasi_format_track(Pc98SasiState *s, int unit, uint32_t lba)
{
    Pc98SasiUnit *u = &s->unit[unit];
    uint8_t fill[PC98_SASI_BLOCK_SIZE];
    uint32_t i;

    if (!u->sectors) {
        return false;
    }
    memset(fill, 0xe5, sizeof(fill));
    for (i = 0; i < u->sectors; i++) {
        if (!pc98_sasi_blk_write(s, unit, lba + i, fill)) {
            return false;
        }
    }
    return true;
}

static void pc98_sasi_check_cmd(Pc98SasiState *s)
{
    int unit = (s->cmd[1] >> 5) & 1;
    uint32_t lba = ((uint32_t)(s->cmd[1] & 0x1f) << 16) |
                   ((uint32_t)s->cmd[2] << 8) | s->cmd[3];
    bool present = pc98_sasi_unit_present(s, unit);

    s->cur_unit = unit;
    switch (s->cmd[0]) {
    case 0x00: /* Test Unit Ready */
        if (present) {
            s->stat = SASI_STAT_GOOD;
            pc98_sasi_set_status(s, SASI_ERROR_NONE);
        } else {
            s->stat = SASI_STAT_CHECK;
            pc98_sasi_set_status(s, SASI_ERROR_NO_DRIVE);
        }
        break;

    case 0x01: /* Recalibrate */
        if (present) {
            s->sector = 0;
            s->stat = SASI_STAT_GOOD;
            pc98_sasi_set_status(s, SASI_ERROR_NONE);
        } else {
            s->stat = SASI_STAT_CHECK;
            pc98_sasi_set_status(s, SASI_ERROR_NO_DRIVE);
        }
        break;

    case 0x03: /* Request Sense: the sense data phase comes first */
        s->sense[0] = s->error;
        s->sense[1] = (uint8_t)((unit << 5) | ((s->sector >> 16) & 0x1f));
        s->sense[2] = (uint8_t)(s->sector >> 8);
        s->sense[3] = (uint8_t)s->sector;
        s->error = SASI_ERROR_NONE;
        s->stat = SASI_STAT_GOOD;
        s->sensepos = 0;
        s->phase = SASI_PHASE_SENSE;
        break;

    case 0x04: /* Format Drive: rejected like the reference board */
        s->sector = 0;
        s->stat = SASI_STAT_GOOD;
        pc98_sasi_set_status(s, SASI_ERROR_COMMAND);
        break;

    case 0x06: /* Format Track */
        s->sector = lba;
        s->stat = SASI_STAT_GOOD;
        if (present && pc98_sasi_format_track(s, unit, lba)) {
            pc98_sasi_set_status(s, SASI_ERROR_NONE);
        } else {
            pc98_sasi_set_status(s, SASI_ERROR_COMMAND);
        }
        break;

    case 0x08: /* Read */
    case 0x0a: /* Write */
        s->sector = lba;
        s->blocks_left = s->cmd[4];
        s->stat = SASI_STAT_GOOD;
        if (!present || s->blocks_left == 0 ||
            !pc98_sasi_blk_read(s, unit, lba, s->buf)) {
            pc98_sasi_set_status(s, SASI_ERROR_COMMAND);
            break;
        }
        s->buf_pos = 0;
        s->phase = s->cmd[0] == 0x08 ? SASI_PHASE_READ : SASI_PHASE_WRITE;
        pc98_sasi_update_dma(s);
        break;

    case 0x0b: /* Seek: no operation on a random-access image */
        s->sector = lba;
        s->stat = SASI_STAT_GOOD;
        pc98_sasi_set_status(s, SASI_ERROR_NONE);
        break;

    case 0xc2: /* Vendor: a ten-byte parameter block follows */
        s->phase = SASI_PHASE_C2;
        s->c2pos = 0;
        s->stat = SASI_STAT_GOOD;
        break;

    default: /* Unknown commands complete without an error */
        pc98_sasi_set_status(s, SASI_ERROR_NONE);
        break;
    }
}

static void pc98_sasi_port80_write(void *opaque, hwaddr addr,
                                   uint64_t val, unsigned size)
{
    Pc98SasiState *s = opaque;

    switch (s->phase) {
    case SASI_PHASE_FREE:
        if (val == 1) { /* select controller 0 */
            s->phase = SASI_PHASE_CMD;
            s->cmdpos = 0;
        }
        break;

    case SASI_PHASE_CMD:
        s->cmd[s->cmdpos++] = (uint8_t)val;
        if (s->cmdpos >= 6) {
            pc98_sasi_check_cmd(s);
        }
        break;

    case SASI_PHASE_C2:
        if (++s->c2pos >= 10) {
            pc98_sasi_set_status(s, SASI_ERROR_NONE);
        }
        break;

    case SASI_PHASE_WRITE:
        pc98_sasi_data_write(s, (uint8_t)val);
        break;

    default:
        break;
    }
}

static uint64_t pc98_sasi_port80_read(void *opaque, hwaddr addr,
                                      unsigned size)
{
    Pc98SasiState *s = opaque;
    uint8_t ret = 0;

    switch (s->phase) {
    case SASI_PHASE_READ:
        ret = pc98_sasi_data_read(s);
        break;

    case SASI_PHASE_STAT:
        ret = s->error ? SASI_STAT_CHECK : s->stat;
        s->phase = SASI_PHASE_MSG;
        break;

    case SASI_PHASE_MSG:
        s->phase = SASI_PHASE_FREE;
        break;

    case SASI_PHASE_SENSE:
        ret = s->sense[s->sensepos];
        if (++s->sensepos >= 4) {
            pc98_sasi_set_status(s, SASI_ERROR_NONE);
        }
        break;

    default:
        break;
    }
    return ret;
}

static void pc98_sasi_port82_write(void *opaque, hwaddr addr,
                                   uint64_t val, unsigned size)
{
    Pc98SasiState *s = opaque;
    uint8_t old = s->ocr;

    s->ocr = (uint8_t)val;
    if ((old & SASI_OCR_RST) && !(val & SASI_OCR_RST)) {
        s->phase = SASI_PHASE_FREE;
    }
    pc98_sasi_update_dma(s);
    pc98_sasi_update_irq(s);
}

static uint64_t pc98_sasi_port82_read(void *opaque, hwaddr addr,
                                      unsigned size)
{
    Pc98SasiState *s = opaque;
    uint8_t ret;

    if (!(s->ocr & SASI_OCR_NRDSW)) {
        /* Drive-type switches: unit 0 in bits 5-3, unit 1 in bits 2-0. */
        return (pc98_sasi_unit_mediatype(s, 0) << 3) |
               pc98_sasi_unit_mediatype(s, 1);
    }
    ret = s->isr_int;
    if (s->isr_int) {
        s->isr_int = 0;
        pc98_sasi_update_irq(s);
    }
    if (s->phase != SASI_PHASE_FREE) {
        ret |= SASI_ISR_BSY | SASI_ISR_REQ;
        switch (s->phase) {
        case SASI_PHASE_CMD:
            ret |= SASI_ISR_CD;
            break;
        case SASI_PHASE_SENSE:
        case SASI_PHASE_READ:
            ret |= SASI_ISR_IO;
            break;
        case SASI_PHASE_STAT:
            ret |= SASI_ISR_CD | SASI_ISR_IO;
            break;
        case SASI_PHASE_MSG:
            ret |= SASI_ISR_MSG | SASI_ISR_CD | SASI_ISR_IO;
            break;
        default:
            break;
        }
    }
    return ret;
}

static uint32_t pc98_sasi_io_read(void *opaque, uint32_t addr)
{
    if (addr == 0x80) {
        return pc98_sasi_port80_read(opaque, addr, 1);
    }
    return pc98_sasi_port82_read(opaque, addr, 1);
}

static void pc98_sasi_io_write(void *opaque, uint32_t addr, uint32_t val)
{
    if (addr == 0x80) {
        pc98_sasi_port80_write(opaque, addr, val, 1);
    } else {
        pc98_sasi_port82_write(opaque, addr, val, 1);
    }
}

static const MemoryRegionPortio pc98_sasi_portio[] = {
    { 0x80, 1, 1, .read = pc98_sasi_io_read, .write = pc98_sasi_io_write },
    { 0x82, 1, 1, .read = pc98_sasi_io_read, .write = pc98_sasi_io_write },
    PORTIO_END_OF_LIST(),
};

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
        warn_report("pc98-sasi: option ROM \x27%s\x27 not found; "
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
        error_setg(errp, "pc98-sasi: could not load option ROM \x27%s\x27", path);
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

    /* The machine asserts reset before realise on this platform. */
    if (s->stat_timer) {
        timer_del(s->stat_timer);
    }
    pc98_sasi_dma_release(s);
    s->phase = SASI_PHASE_FREE;
    s->ocr = 0;
    s->error = SASI_ERROR_NONE;
    s->stat = SASI_STAT_GOOD;
    s->isr_int = 0;
    s->sector = 0;
    if (s->irq) {
        pc98_sasi_update_irq(s);
    }
}

static const VMStateDescription vmstate_pc98_sasi = {
    .name = "pc98-sasi",
    .version_id = 2,
    .minimum_version_id = 2,
    .fields = (const VMStateField[]) {
        VMSTATE_UINT8(phase, Pc98SasiState),
        VMSTATE_UINT8(ocr, Pc98SasiState),
        VMSTATE_UINT8(error, Pc98SasiState),
        VMSTATE_UINT8(stat, Pc98SasiState),
        VMSTATE_UINT8(isr_int, Pc98SasiState),
        VMSTATE_UINT8(cur_unit, Pc98SasiState),
        VMSTATE_UINT32(sector, Pc98SasiState),
        VMSTATE_UINT32(blocks_left, Pc98SasiState),
        VMSTATE_UINT32(buf_pos, Pc98SasiState),
        VMSTATE_UINT8_ARRAY(buf, Pc98SasiState, PC98_SASI_BLOCK_SIZE),
        VMSTATE_BOOL(dma_active, Pc98SasiState),
        VMSTATE_TIMER_PTR(stat_timer, Pc98SasiState),
        VMSTATE_END_OF_LIST()
    }
};

static void pc98_sasi_realize(DeviceState *dev, Error **errp)
{
    Pc98SasiState *s = PC98_SASI(dev);
    ISADevice *isa = ISA_DEVICE(dev);
    ISABus *bus = ISA_BUS(qdev_get_parent_bus(dev));
    int i;

    if (!pc98_sasi_mem) {
        error_setg(errp, "pc98-sasi: PC-98 memory controller not available");
        return;
    }
    s->mem = pc98_sasi_mem;
    for (i = 0; i < PC98_SASI_UNITS; i++) {
        BlockBackend *blk = s->unit[i].blk;
        uint64_t perm;

        if (!blk) {
            continue;
        }
        /* blk_set_perm() returns 0 or a negative errno, not a bool. */
        perm = BLK_PERM_CONSISTENT_READ |
               (blk_supports_write_perm(blk) ? BLK_PERM_WRITE : 0);
        if (blk_set_perm(blk, perm, BLK_PERM_ALL, errp) < 0) {
            return;
        }
    }
    s->irq = isa_get_irq(isa, s->irq_num);
    s->dma = isa_bus_get_dma(bus, 0);
    s->stat_timer = timer_new_ns(QEMU_CLOCK_VIRTUAL,
                                 pc98_sasi_stat_timer, s);
    isa_register_portio_list(isa, &s->portio, 0, pc98_sasi_portio, s,
                             "pc98-sasi");
    pc98_sasi_load_rom(s, errp);
}

static void pc98_sasi_unrealize(DeviceState *dev)
{
    Pc98SasiState *s = PC98_SASI(dev);

    pc98_sasi_dma_release(s);
    timer_free(s->stat_timer);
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
