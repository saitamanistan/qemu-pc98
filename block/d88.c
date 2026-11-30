/*
 * QEMU Block driver for D88 disk images (PC-98 family floppy images)
 *
 * Proof of concept: read-only support, aimed at booting 1.2 MB (2HD)
 * floppy images directly with -drive file=image.d88,if=floppy,format=d88
 * on the pc98 machine, without converting them to raw images first.
 *
 * The D88 format (as used by Neko Project II and other PC-98 emulators):
 *
 *   Header, 688 bytes:
 *     0x00  disk name (16 bytes, NUL padded)
 *     0x10  reserved (9 bytes)
 *     0x19  write-protect flag (0x10 = protected)
 *     0x1a  media type (0x00 = 2D, 0x10 = 2DD, 0x20 = 2HD,
 *                       0x30 = 1D, 0x40 = 1DD)
 *     0x1b  disk size in bytes (uint32 LE)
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
 * The driver builds a (C, H, R) -> file offset map at open time and
 * serves the linear byte range the floppy controller asks for, using
 * the geometry (cylinders/heads/sectors-per-track/sector size) taken
 * from the media type and the first recorded track.  Sectors missing
 * from the image read back as zeroes.
 *
 * Limitations of this POC:
 *   - Read-only.
 *   - One uniform geometry per image, taken from the first recorded
 *     track; images with mixed sector sizes/counts (some copy
 *     protections) are not reproduced faithfully.
 *   - Deleted-data marks and per-sector FDC status are ignored.
 */

#include "qemu/osdep.h"
#include "qapi/error.h"
#include "block/block-io.h"
#include "block/block_int.h"
#include "qemu/module.h"
#include "qemu/bswap.h"

#define D88_HEADER_SIZE   688
#define D88_MAX_TRACKS    164
#define D88_SECTOR_HDR    16
#define D88_MAX_SECTORS   64    /* per track, sanity bound */

typedef struct D88Sector {
    uint8_t r;              /* sector number */
    uint32_t logical_size;  /* 128 << N */
    uint32_t data_len;      /* bytes actually stored in the file */
    int64_t offset;         /* file offset of the sector data */
} D88Sector;

typedef struct D88Track {
    int n_sectors;
    D88Sector *sectors;
} D88Track;

typedef struct BDRVD88State {
    CoMutex lock;
    D88Track tracks[D88_MAX_TRACKS];
    int heads;              /* 1 or 2 */
    int cylinders;
    int spt;                /* sectors per track */
    uint32_t secsize;       /* logical sector size in bytes */
} BDRVD88State;

static int d88_probe(const uint8_t *buf, int buf_size, const char *filename)
{
    uint32_t disk_size, first_track;

    if (buf_size < D88_HEADER_SIZE) {
        return 0;
    }
    /* media type must be one of the known values */
    switch (buf[0x1a]) {
    case 0x00:  /* 2D */
    case 0x10:  /* 2DD */
    case 0x20:  /* 2HD */
    case 0x30:  /* 1D */
    case 0x40:  /* 1DD */
        break;
    default:
        return 0;
    }
    disk_size = le32_to_cpu(*(uint32_t *)(buf + 0x1b));
    if (disk_size < D88_HEADER_SIZE) {
        return 0;
    }
    /* the first recorded track virtually always starts right after
     * the header; an unrecorded track 0 is also possible */
    first_track = le32_to_cpu(*(uint32_t *)(buf + 0x20));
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
    uint8_t hdr[D88_SECTOR_HDR];
    int64_t pos = toff;
    int count, i, ret;

    ret = bdrv_pread(bs->file, pos, D88_SECTOR_HDR, hdr, 0);
    if (ret < 0) {
        error_setg(errp, "d88: cannot read track %d header", tidx);
        return ret;
    }
    count = le16_to_cpu(*(uint16_t *)(hdr + 4));
    if (count < 1 || count > D88_MAX_SECTORS) {
        error_setg(errp, "d88: track %d has implausible sector count %d",
                   tidx, count);
        return -EINVAL;
    }

    s->tracks[tidx].sectors = g_new0(D88Sector, count);
    s->tracks[tidx].n_sectors = count;

    for (i = 0; i < count; i++) {
        D88Sector *sec = &s->tracks[tidx].sectors[i];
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
        dlen = le16_to_cpu(*(uint16_t *)(hdr + 14));
        sec->r = hdr[2];
        sec->logical_size = 128u << hdr[3];
        sec->data_len = dlen;
        sec->offset = pos + D88_SECTOR_HDR;
        pos += D88_SECTOR_HDR + dlen;
    }
    return 0;
}

static int d88_open(BlockDriverState *bs, QDict *options, int flags,
                    Error **errp)
{
    BDRVD88State *s = bs->opaque;
    uint8_t header[D88_HEADER_SIZE];
    uint8_t media;
    int64_t file_len;
    int i, ret, first_track = -1, last_track = -1;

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

    media = header[0x1a];
    switch (media) {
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
        error_setg(errp, "d88: unknown media type 0x%02x", media);
        return -EINVAL;
    }

    for (i = 0; i < D88_MAX_TRACKS; i++) {
        uint32_t toff = le32_to_cpu(*(uint32_t *)(header + 0x20 + 4 * i));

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
        if (first_track < 0) {
            first_track = i;
        }
        last_track = i;
    }

    if (first_track < 0) {
        error_setg(errp, "d88: image contains no recorded tracks");
        ret = -EINVAL;
        goto fail;
    }

    /* Geometry from the first recorded track; the FDC picks its
     * format from the total size we report, so make it match the
     * equivalent raw image (e.g. 80 * 2 * 8 * 1024 for 2HD). */
    s->spt = s->tracks[first_track].n_sectors;
    s->secsize = s->tracks[first_track].sectors[0].logical_size;
    s->cylinders = last_track / s->heads + 1;
    if (s->secsize == 0 ||
        ((uint64_t)s->cylinders * s->heads * s->spt * s->secsize) % 512) {
        error_setg(errp, "d88: unsupported geometry (cyl=%d heads=%d "
                   "spt=%d secsize=%u)", s->cylinders, s->heads,
                   s->spt, s->secsize);
        ret = -EINVAL;
        goto fail;
    }
    bs->total_sectors = (uint64_t)s->cylinders * s->heads * s->spt *
                        s->secsize / 512;

    qemu_co_mutex_init(&s->lock);
    return 0;

fail:
    for (i = 0; i < D88_MAX_TRACKS; i++) {
        g_free(s->tracks[i].sectors);
        s->tracks[i].sectors = NULL;
        s->tracks[i].n_sectors = 0;
    }
    return ret;
}

static void d88_refresh_limits(BlockDriverState *bs, Error **errp)
{
    bs->bl.request_alignment = BDRV_SECTOR_SIZE; /* No sub-sector I/O */
}

static const D88Sector *d88_find_sector(BDRVD88State *s, int cyl, int head,
                                        int r)
{
    int tidx = cyl * s->heads + head;
    D88Track *t;
    int i;

    if (tidx < 0 || tidx >= D88_MAX_TRACKS) {
        return NULL;
    }
    t = &s->tracks[tidx];
    for (i = 0; i < t->n_sectors; i++) {
        if (t->sectors[i].r == r) {
            return &t->sectors[i];
        }
    }
    return NULL;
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
        uint64_t vsec = pos / s->secsize;
        uint32_t within = pos % s->secsize;
        int cyl = vsec / (s->heads * s->spt);
        int rem = vsec % (s->heads * s->spt);
        int head = rem / s->spt;
        int r = rem % s->spt + 1;
        int64_t n = MIN((int64_t)s->secsize - within, bytes - done);
        const D88Sector *sec = d88_find_sector(s, cyl, head, r);
        uint8_t bounce[512];

        if (sec && within < sec->data_len) {
            n = MIN(n, (int64_t)sec->data_len - within);
            while (n > 0) {
                int chunk = MIN(n, (int64_t)sizeof(bounce));

                ret = bdrv_co_pread(bs->file, sec->offset + within,
                                    chunk, bounce, 0);
                if (ret < 0) {
                    goto out;
                }
                qemu_iovec_from_buf(qiov, done, bounce, chunk);
                done += chunk;
                within += chunk;
                n -= chunk;
            }
        } else {
            /* sector not recorded (or short data): read as zeroes */
            memset(bounce, 0, sizeof(bounce));
            while (n > 0) {
                int chunk = MIN(n, (int64_t)sizeof(bounce));

                qemu_iovec_from_buf(qiov, done, bounce, chunk);
                done += chunk;
                n -= chunk;
            }
        }
    }

out:
    qemu_co_mutex_unlock(&s->lock);
    return ret;
}

static void d88_close(BlockDriverState *bs)
{
    BDRVD88State *s = bs->opaque;
    int i;

    for (i = 0; i < D88_MAX_TRACKS; i++) {
        g_free(s->tracks[i].sectors);
    }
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

static void bdrv_d88_init(void)
{
    bdrv_register(&bdrv_d88);
}

block_init(bdrv_d88_init);
