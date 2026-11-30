/*
 * D88 floppy image layout access (PC-98 family)
 *
 * The D88 block driver (block/d88.c) keeps the per-track sector map of an
 * image.  The PC-98 floppy controller needs this map because D88 images can
 * mix sector sizes and counts between tracks and may contain duplicate or
 * "wrong" sector IDs (copy protection), none of which a flat raw image can
 * express.
 *
 * Tracks are addressed by their D88 track table index, which is
 * cylinder * heads + head (heads = 2 for 2D/2DD/2HD, 1 for 1D/1DD).
 * Sector data is read through the ordinary block layer at
 * track_index * slot_size + sector_offset.
 */

#ifndef BLOCK_D88_H
#define BLOCK_D88_H

#include "qemu/osdep.h"

typedef struct D88SectorInfo {
    uint8_t c;          /* ID: cylinder */
    uint8_t h;          /* ID: head */
    uint8_t r;          /* ID: sector number */
    uint8_t n;          /* ID: size code, size = 128 << n */
    uint32_t size;      /* logical sector size in bytes */
    bool deleted;       /* deleted-data mark */
    uint8_t status;     /* recorded FDC status (0 = normal) */
    int64_t voffset;    /* offset of the sector in the block device */
} D88SectorInfo;

typedef struct D88Geometry {
    int media;          /* D88 media type byte (0x20 = 2HD, 0x10 = 2DD, ...) */
    int heads;          /* 1 or 2 */
    int cylinders;      /* number of cylinders with recorded tracks */
} D88Geometry;

/* True if @bs is a D88 image node. */
bool bdrv_is_d88(BlockDriverState *bs);

/*
 * True if @bs is any PC-98 floppy image whose per-track layout is available
 * through the bdrv_d88_* accessors (D88 and NFD r0).
 */
bool bdrv_is_pc98_floppy(BlockDriverState *bs);

/* Fill @geo; returns 0 on success, -EINVAL if @bs is not a D88 image. */
int bdrv_d88_get_geometry(BlockDriverState *bs, D88Geometry *geo);

/*
 * Number of sectors recorded in track @tidx, 0 for an unrecorded track,
 * -EINVAL if @bs is not D88 or @tidx is out of range.
 */
int bdrv_d88_track_sectors(BlockDriverState *bs, int tidx);

/*
 * Total logical bytes recorded in track @tidx (the sectors back to back,
 * which is exactly how the block layer exposes the track).  This is what
 * the floppy controller uses to treat a track as a uniform byte stream.
 * Returns 0 for an unrecorded track, -EINVAL on a bad index.
 */
int bdrv_d88_track_bytes(BlockDriverState *bs, int tidx);

/*
 * Describe the @idx-th sector (in recorded, i.e. rotational, order) of
 * track @tidx.  Returns 0 or -EINVAL.
 */
int bdrv_d88_sector_info(BlockDriverState *bs, int tidx, int idx,
                         D88SectorInfo *info);

/*
 * Find sector R=@r in track @tidx.  A sector whose whole ID (C, H, R)
 * matches wins; otherwise the first sector with a matching R is used so
 * that images whose C/H fields disagree with the physical position still
 * work.  Duplicate IDs resolve to the first one in rotational order.
 * Returns the sector index in the track, or -1 if there is none.
 */
int bdrv_d88_find_sector(BlockDriverState *bs, int tidx, int c, int h, int r);

#endif
