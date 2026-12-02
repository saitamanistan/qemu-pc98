/*
 * NEC PC-98 SASI hard-disk host adapter
 * Copyright (C) 2026 Awe Morris
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
#ifndef HW_SCSI_PC98_SASI_H
#define HW_SCSI_PC98_SASI_H

typedef struct Pc98MemState Pc98MemState;

#define TYPE_PC98_SASI "pc98-sasi"

/*
 * Hand the machine's memory controller to the SASI device model.  The
 * board is created by the user (-device pc98-sasi), so unlike the -92
 * SCSI board it cannot receive the pointer from pc98_scsi_init()-style
 * machine code; pc98.c publishes it here during machine init, before
 * any user device is realised (the pc98_pci_set_d000_mem pattern).
 * The device needs it to register its option ROM window behind the
 * C-Bus POST shadow-RAM gate.
 */
void pc98_sasi_set_mem(Pc98MemState *mem);

#endif
