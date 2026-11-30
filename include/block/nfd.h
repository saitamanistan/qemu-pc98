/*
 * NFD (T98-NEXT "T98FDDIMAGE.R0") floppy image layout access
 *
 * The NFD r0 format stores a 163 x 26 table of sector descriptors and the
 * sector data in table order (not C/H/S order).  It can therefore describe
 * the same mixed geometry as a D88 image (one layout keeps 16 x 256-byte sectors on
 * track 0 and 1024-byte sectors elsewhere).
 *
 * This header exposes the same per-track view as <block/d88.h>; the public
 * bdrv_d88_* accessors in block/d88.c dispatch here when the node is NFD, so
 * the PC-98 floppy controller needs no special casing.
 */

#ifndef BLOCK_NFD_H
#define BLOCK_NFD_H

#include "qemu/osdep.h"
#include "block/d88.h"

/* True if @bs is an NFD r0 image node. */
bool bdrv_is_nfd(BlockDriverState *bs);

int bdrv_nfd_get_geometry(BlockDriverState *bs, D88Geometry *geo);
int bdrv_nfd_track_sectors(BlockDriverState *bs, int tidx);
int bdrv_nfd_sector_info(BlockDriverState *bs, int tidx, int idx,
                         D88SectorInfo *info);
int bdrv_nfd_find_sector(BlockDriverState *bs, int tidx, int c, int h, int r);
int bdrv_nfd_track_bytes(BlockDriverState *bs, int tidx);

#endif
