/*
 * QEMU Block driver for D88 disk images (PC-98 family floppy images)
 *
 * Read-only support for booting and reading D88 floppy images directly with
 * -drive file=image.d88,if=floppy,format=d88 on the pc98 machines, without
 * converting them to raw images first.
 *
 * The D88 format (as used by Neko Project II and other PC-98 emulators):
 *
 *   Header, 688 bytes:
 *     0x00  disk name (16 bytes, NUL padded)
 *     0x10  reserved (10 bytes)
 *     0x1a  write-protect flag (0x10 = protected)
 *     0x1b  media type (0x00 = 2D, 0x10 = 2DD, 0x20 = 2HD,
 *                       0x30 = 1D, 0x40 = 1DD)
 *     0x1c  disk size in bytes (uint32 LE)
 *     0x20  track offset table: 164 x uint32 LE, file offset of each
 *           track's data, 0 = track not recorded.  Table index is
 *           cylinder * heads + head.
 *
 *   Each recorded track is a sequence of sector records:
 *     +0    cylinder (C)
 *     +1    head (H)
 *     +2    sector number (R)
 *     +3    sector size code (N); logical size = 128 << N
 *     +4    number of sectors in this track (uint16 LE, repeated
 *           in every sector record of the track)
 *     +6    density (0x00 = MFM, 0x40 = FM)
 *     +7    deleted-data mark (0x10 = deleted)
 *     +8    FDC status code (0x00 = normal)
 *     +9    reserved (5 bytes)
 *     +14   data length of this sector (uint16 LE)
 *     +16   sector data (data length bytes)
 *
 * D88 images may mix sector sizes and sector counts between tracks (e.g.
 * 16 x 256 bytes on track 0 and 5 x 1024 bytes elsewhere) and may carry
 * duplicate or inconsistent sector IDs as copy protection.  A flat raw
 * image cannot represent that, so the driver keeps the full per-track
 * sector map and exports it through <block/d88.h> for the PC-98 floppy
 * controller, which then emulates the real track layout.
 *
 * For other users of the block layer the image is exposed as a flat
 * device made of one fixed-size slot per track.  Slot "tidx" starts at
 * tidx * slot_size, where slot_size is the largest track size (rounded up
 * to 512 bytes), and holds the track's sectors back to back, each padded
 * to its logical size, in recorded order.
 *
 * Limitations:
 *   - Read-only.
 *   - Deleted-data marks and per-sector FDC status are recorded but not
 *     yet reported to the guest.
 */

#include "qemu/osdep.h"
#include "qapi/error.h"
#include "block/block-io.h"
#include "block/block_int.h"
#include "block/d88.h"
#include "block/nfd.h"
#include "qemu/module.h"
#include "qemu/bswap.h"

#define D88_HEADER_SIZE   688
#define D88_MAX_TRACKS    164
#define D88_SECTOR_HDR    16
#define D88_MAX_SECTORS   128   /* per track, sanity bound */
#define D88_MAX_SIZE_CODE 6     /* 8192-byte sectors */

typedef struct D88Sector {
    uint8_t c, h, r, n;
    uint8_t deleted;
    uint8_t status;
    uint32_t logical_size;  /* 128 << N */
    uint32_t data_len;      /* bytes actually stored in the file */
    int64_t offset;         /* file offset of the sector data */
    uint32_t voffset;       /* offset inside the track's flat slot */
} D88Sector;

typedef struct D88Track {
    int n_sectors;
    uint32_t bytes;         /* sum of the logical sector sizes */
    D88Sector *sectors;
} D88Track;

typedef struct BDRVD88State {
    CoMutex lock;
    D88Track tracks[D88_MAX_TRACKS];
    int media;
    int heads;              /* 1 or 2 */
    int cylinders;
    uint32_t slot_size;     /* bytes per track in the flat view */
} BDRVD88State;

static int d88_probe(const uint8_t *buf, int buf_size, const char *filename)
{
    uint32_t disk_size, first_track;

    if (buf_size < D88_HEADER_SIZE) {
        return 0;
    }
    /* media type must be one of the known values */
    switch (buf[0x1b]) {
    case 0x00:  /* 2D */
    case 0x10:  /* 2DD */
    case 0x20:  /* 2HD */
    case 0x30:  /* 1D */
    case 0x40:  /* 1DD */
        break;
    default:
        return 0;
    }
    disk_size = ldl_le_p(buf + 0x1c);
    if (disk_size < D88_HEADER_SIZE) {
        return 0;
    }
    /* the first recorded track virtually always starts right after
     * the header; an unrecorded track 0 is also possible */
    first_track = ldl_le_p(buf + 0x20);
    if (first_track != 0 && first_track != D88_HEADER_SIZE) {
        return 0;
    }
    return 2;
}

/* Parse one track's sector records into s->tracks[tidx]. */
static int d88_parse_track(BlockDriverState *bs, int tidx, int64_t toff,
                           int64_t file_len, Error **errp)
{
    BDRVD88State *s = bs->opaque;
    D88Track *t = &s->tracks[tidx];
    uint8_t hdr[D88_SECTOR_HDR];
    int64_t pos = toff;
    int count, i, ret;

    ret = bdrv_pread(bs->file, pos, D88_SECTOR_HDR, hdr, 0);
    if (ret < 0) {
        error_setg(errp, "d88: cannot read track %d header", tidx);
        return ret;
    }
    count = lduw_le_p(hdr + 4);
    if (count < 1 || count > D88_MAX_SECTORS) {
        error_setg(errp, "d88: track %d has implausible sector count %d",
                   tidx, count);
        return -EINVAL;
    }

    t->sectors = g_new0(D88Sector, count);
    t->n_sectors = count;
    t->bytes = 0;

    for (i = 0; i < count; i++) {
        D88Sector *sec = &t->sectors[i];
        uint32_t dlen;

        if (pos + D88_SECTOR_HDR > file_len) {
            error_setg(errp, "d88: track %d truncated at sector %d",
                       tidx, i);
            return -EINVAL;
        }
        ret = bdrv_pread(bs->file, pos, D88_SECTOR_HDR, hdr, 0);
        if (ret < 0) {
            error_setg(errp, "d88: cannot read track %d sector %d",
                       tidx, i);
            return ret;
        }
        if (hdr[3] > D88_MAX_SIZE_CODE) {
            error_setg(errp, "d88: track %d sector %d has size code %d",
                       tidx, i, hdr[3]);
            return -EINVAL;
        }
        dlen = lduw_le_p(hdr + 14);
        sec->c = hdr[0];
        sec->h = hdr[1];
        sec->r = hdr[2];
        sec->n = hdr[3];
        sec->deleted = hdr[7];
        sec->status = hdr[8];
        sec->logical_size = 128u << hdr[3];
        sec->data_len = dlen;
        sec->offset = pos + D88_SECTOR_HDR;
        sec->voffset = t->bytes;
        t->bytes += sec->logical_size;
        pos += D88_SECTOR_HDR + dlen;
    }
    return 0;
}

static void d88_free_tracks(BDRVD88State *s)
{
    int i;

    for (i = 0; i < D88_MAX_TRACKS; i++) {
        g_free(s->tracks[i].sectors);
        s->tracks[i].sectors = NULL;
        s->tracks[i].n_sectors = 0;
    }
}

static int d88_open(BlockDriverState *bs, QDict *options, int flags,
                    Error **errp)
{
    BDRVD88State *s = bs->opaque;
    uint8_t header[D88_HEADER_SIZE];
    int64_t file_len;
    int i, ret, last_track = -1;
    uint32_t max_bytes = 0;

    GLOBAL_STATE_CODE();

    bdrv_graph_rdlock_main_loop();
    ret = bdrv_apply_auto_read_only(bs, NULL, errp);
    bdrv_graph_rdunlock_main_loop();
    if (ret < 0) {
        return ret;
    }

    ret = bdrv_open_file_child(NULL, options, "file", bs, errp);
    if (ret < 0) {
        return ret;
    }

    GRAPH_RDLOCK_GUARD_MAINLOOP();

    file_len = bdrv_getlength(bs->file->bs);
    if (file_len < D88_HEADER_SIZE) {
        error_setg(errp, "d88: file too small for a D88 header");
        return -EINVAL;
    }

    ret = bdrv_pread(bs->file, 0, D88_HEADER_SIZE, header, 0);
    if (ret < 0) {
        error_setg(errp, "d88: cannot read header");
        return ret;
    }

    s->media = header[0x1b];
    switch (s->media) {
    case 0x30:  /* 1D */
    case 0x40:  /* 1DD */
        s->heads = 1;
        break;
    case 0x00:  /* 2D */
    case 0x10:  /* 2DD */
    case 0x20:  /* 2HD */
        s->heads = 2;
        break;
    default:
        error_setg(errp, "d88: unknown media type 0x%02x", s->media);
        return -EINVAL;
    }

    for (i = 0; i < D88_MAX_TRACKS; i++) {
        uint32_t toff = ldl_le_p(header + 0x20 + 4 * i);

        if (toff == 0) {
            continue;
        }
        if (toff < D88_HEADER_SIZE || toff >= file_len) {
            error_setg(errp, "d88: track %d offset out of range", i);
            ret = -EINVAL;
            goto fail;
        }
        ret = d88_parse_track(bs, i, toff, file_len, errp);
        if (ret < 0) {
            goto fail;
        }
        last_track = i;
        max_bytes = MAX(max_bytes, s->tracks[i].bytes);
    }

    if (last_track < 0) {
        error_setg(errp, "d88: image contains no recorded tracks");
        ret = -EINVAL;
        goto fail;
    }

    s->cylinders = last_track / s->heads + 1;
    s->slot_size = ROUND_UP(max_bytes, 512);
    bs->total_sectors = (uint64_t)s->cylinders * s->heads * s->slot_size / 512;

    qemu_co_mutex_init(&s->lock);
    return 0;

fail:
    d88_free_tracks(s);
    return ret;
}

static void d88_refresh_limits(BlockDriverState *bs, Error **errp)
{
    BDRVD88State *s = bs->opaque;
    /* Reads go through the flat slot view; keep the sector hint at 512
     * unless a smaller minimum sector size is known from the geometry. */
    (void)s;
    bs->bl.request_alignment = BDRV_SECTOR_SIZE;
}

static int coroutine_fn GRAPH_RDLOCK
d88_co_preadv(BlockDriverState *bs, int64_t offset, int64_t bytes,
              QEMUIOVector *qiov, BdrvRequestFlags flags)
{
    BDRVD88State *s = bs->opaque;
    int64_t done = 0;
    int ret = 0;

    qemu_co_mutex_lock(&s->lock);

    while (done < bytes) {
        int64_t pos = offset + done;
        int tidx = pos / s->slot_size;
        uint32_t within = pos % s->slot_size;
        int64_t n = MIN((int64_t)s->slot_size - within, bytes - done);
        const D88Track *t = tidx < D88_MAX_TRACKS ? &s->tracks[tidx] : NULL;
        const D88Sector *sec = NULL;
        int i;

        for (i = 0; t && i < t->n_sectors; i++) {
            const D88Sector *c = &t->sectors[i];

            if (within >= c->voffset && within < c->voffset + c->logical_size) {
                sec = c;
                break;
            }
        }

        if (sec) {
            uint32_t rel = within - sec->voffset;

            n = MIN(n, (int64_t)sec->logical_size - rel);
            if (rel < sec->data_len) {
                uint8_t bounce[512];
                int64_t avail = MIN(n, (int64_t)sec->data_len - rel);

                /* stored part */
                while (avail > 0) {
                    int chunk = MIN(avail, (int64_t)sizeof(bounce));

                    ret = bdrv_co_pread(bs->file, sec->offset + rel,
                                        chunk, bounce, 0);
                    if (ret < 0) {
                        goto out;
                    }
                    qemu_iovec_from_buf(qiov, done, bounce, chunk);
                    done += chunk;
                    rel += chunk;
                    n -= chunk;
                    avail -= chunk;
                }
            }
        } else if (t && tidx < D88_MAX_TRACKS && t->n_sectors) {
            /* padding after the last sector of the track */
            n = MIN(n, (int64_t)s->slot_size - within);
        }

        /* remaining bytes of this piece (unrecorded, short data, padding) */
        if (n > 0) {
            qemu_iovec_memset(qiov, done, 0, n);
            done += n;
        }
    }

out:
    qemu_co_mutex_unlock(&s->lock);
    return ret;
}

static void d88_close(BlockDriverState *bs)
{
    d88_free_tracks(bs->opaque);
}

static BlockDriver bdrv_d88 = {
    .format_name         = "d88",
    .instance_size       = sizeof(BDRVD88State),
    .bdrv_probe          = d88_probe,
    .bdrv_open           = d88_open,
    .bdrv_child_perm     = bdrv_default_perms,
    .bdrv_refresh_limits = d88_refresh_limits,
    .bdrv_co_preadv      = d88_co_preadv,
    .bdrv_close          = d88_close,
    .is_format           = true,
};

/* ---- layout access for the PC-98 floppy controller ---- */

bool bdrv_is_d88(BlockDriverState *bs)
{
    return bs && bs->drv == &bdrv_d88;
}

bool bdrv_is_pc98_floppy(BlockDriverState *bs)
{
    return bdrv_is_d88(bs) || bdrv_is_nfd(bs);
}

int bdrv_d88_get_geometry(BlockDriverState *bs, D88Geometry *geo)
{
    if (bdrv_is_nfd(bs)) {
        return bdrv_nfd_get_geometry(bs, geo);
    }
    BDRVD88State *s;

    if (!bdrv_is_d88(bs)) {
        return -EINVAL;
    }
    s = bs->opaque;
    geo->media = s->media;
    geo->heads = s->heads;
    geo->cylinders = s->cylinders;
    return 0;
}

int bdrv_d88_track_sectors(BlockDriverState *bs, int tidx)
{
    if (bdrv_is_nfd(bs)) {
        return bdrv_nfd_track_sectors(bs, tidx);
    }
    BDRVD88State *s;

    if (!bdrv_is_d88(bs) || tidx < 0 || tidx >= D88_MAX_TRACKS) {
        return -EINVAL;
    }
    s = bs->opaque;
    return s->tracks[tidx].n_sectors;
}

int bdrv_d88_track_bytes(BlockDriverState *bs, int tidx)
{
    if (bdrv_is_nfd(bs)) {
        return bdrv_nfd_track_bytes(bs, tidx);
    }
    BDRVD88State *s;

    if (!bdrv_is_d88(bs) || tidx < 0 || tidx >= D88_MAX_TRACKS) {
        return -EINVAL;
    }
    s = bs->opaque;
    return s->tracks[tidx].bytes;
}

int bdrv_d88_sector_info(BlockDriverState *bs, int tidx, int idx,
                         D88SectorInfo *info)
{
    if (bdrv_is_nfd(bs)) {
        return bdrv_nfd_sector_info(bs, tidx, idx, info);
    }
    BDRVD88State *s;
    const D88Sector *sec;

    if (!bdrv_is_d88(bs) || tidx < 0 || tidx >= D88_MAX_TRACKS) {
        return -EINVAL;
    }
    s = bs->opaque;
    if (idx < 0 || idx >= s->tracks[tidx].n_sectors) {
        return -EINVAL;
    }
    sec = &s->tracks[tidx].sectors[idx];
    info->c = sec->c;
    info->h = sec->h;
    info->r = sec->r;
    info->n = sec->n;
    info->size = sec->logical_size;
    info->deleted = sec->deleted != 0;
    info->status = sec->status;
    info->voffset = (int64_t)tidx * s->slot_size + sec->voffset;
    return 0;
}

int bdrv_d88_find_sector(BlockDriverState *bs, int tidx, int c, int h, int r)
{
    if (bdrv_is_nfd(bs)) {
        return bdrv_nfd_find_sector(bs, tidx, c, h, r);
    }
    BDRVD88State *s;
    const D88Track *t;
    int i, by_r = -1;

    if (!bdrv_is_d88(bs) || tidx < 0 || tidx >= D88_MAX_TRACKS) {
        return -1;
    }
    s = bs->opaque;
    t = &s->tracks[tidx];
    for (i = 0; i < t->n_sectors; i++) {
        if (t->sectors[i].r != r) {
            continue;
        }
        if (t->sectors[i].c == c && t->sectors[i].h == h) {
            return i;
        }
        if (by_r < 0) {
            by_r = i;
        }
    }
    return by_r;
}

static void bdrv_d88_init(void)
{
    bdrv_register(&bdrv_d88);
}

block_init(bdrv_d88_init);
