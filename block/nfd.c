/*
 * QEMU Block driver for NFD (T98-NEXT "T98FDDIMAGE.R0") floppy images
 *
 * Read-only support for the NFD r0 format used by T98-NEXT, Neko Project II
 * and NP21W on PC-98.
 *
 * Header:
 *   0x000  char  szFileID[15]      "T98FDDIMAGE.R0"
 *   0x00f  char  reserve[1]
 *   0x010  char  comment[0x100]
 *   0x110  uint32 dwHeadSize       offset of the data area
 *   0x114  uint8  flProtect
 *   0x115  uint8  byHead           1 or 2
 *   0x116  char  reserve[10]
 *   0x120  NFD_SECT_ID si[163][26] sector descriptors
 *
 * Sector descriptor (16 bytes):
 *   +0 C  +1 H  +2 R  +3 N (size = 128 << N)  +4 MFM  +5 DDAM
 *   +6 status  +7 ST0  +8 ST1  +9 ST2  +10 PDA  +11 reserved[5]
 *   C == 0xff means the slot holds no sector.
 *
 * Sector data is stored from dwHeadSize in the order the descriptors appear
 * in the table, each 128 << N bytes long.
 *
 * Like the D88 driver, the image is exposed to the block layer as one fixed
 * size slot per track holding the track's sectors back to back; the PC-98
 * floppy controller reads the tracks as byte streams.
 */

#include "qemu/osdep.h"
#include "qapi/error.h"
#include "block/block-io.h"
#include "block/block_int.h"
#include "block/d88.h"
#include "block/nfd.h"
#include "qemu/module.h"
#include "qemu/bswap.h"

#define NFD_ID_OFFSET      0x000
#define NFD_ID_LEN         15
#define NFD_HEADSIZE_OFF   0x110
#define NFD_BYHEAD_OFF     0x115
#define NFD_TABLE_OFF      0x120
#define NFD_MAX_TRACKS     163
#define NFD_TRACK_SLOTS    26
#define NFD_SECTOR_HDR     16
#define NFD_MAX_SIZE_CODE  6

typedef struct NFDSector {
    uint8_t c, h, r, n;
    uint8_t status;
    bool deleted;
    uint32_t logical_size;
    int64_t offset;
    uint32_t voffset;
} NFDSector;

typedef struct NFDTrack {
    int n_sectors;
    uint32_t bytes;
    NFDSector *sectors;
} NFDTrack;

typedef struct BDRVNFDState {
    CoMutex lock;
    NFDTrack tracks[NFD_MAX_TRACKS];
    int media;
    int heads;
    int cylinders;
    uint32_t slot_size;
} BDRVNFDState;

static int nfd_probe(const uint8_t *buf, int buf_size, const char *filename)
{
    if (buf_size < NFD_TABLE_OFF) {
        return 0;
    }
    if (memcmp(buf + NFD_ID_OFFSET, "T98FDDIMAGE.R0", NFD_ID_LEN) != 0) {
        return 0;
    }
    return 2;
}

static void nfd_free_tracks(BDRVNFDState *s)
{
    int i;

    for (i = 0; i < NFD_MAX_TRACKS; i++) {
        g_free(s->tracks[i].sectors);
        s->tracks[i].sectors = NULL;
        s->tracks[i].n_sectors = 0;
        s->tracks[i].bytes = 0;
    }
}

static int nfd_open(BlockDriverState *bs, QDict *options, int flags,
                    Error **errp)
{
    BDRVNFDState *s = bs->opaque;
    uint8_t head[NFD_TABLE_OFF];
    uint8_t *table = NULL;
    int64_t file_len, data_off;
    uint32_t head_size;
    int i, j, ret, last_track = -1;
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
    if (file_len < NFD_TABLE_OFF) {
        error_setg(errp, "nfd: file too small for an NFD header");
        return -EINVAL;
    }
    ret = bdrv_pread(bs->file, 0, NFD_TABLE_OFF, head, 0);
    if (ret < 0) {
        error_setg(errp, "nfd: cannot read header");
        return ret;
    }
    if (memcmp(head + NFD_ID_OFFSET, "T98FDDIMAGE.R0", NFD_ID_LEN) != 0) {
        error_setg(errp, "nfd: bad file id");
        return -EINVAL;
    }

    head_size = ldl_le_p(head + NFD_HEADSIZE_OFF);
    if (head_size < NFD_TABLE_OFF || head_size > file_len) {
        error_setg(errp, "nfd: implausible header size 0x%x", head_size);
        return -EINVAL;
    }
    s->heads = head[NFD_BYHEAD_OFF] == 1 ? 1 : 2;
    data_off = head_size;

    table = g_malloc0((size_t)NFD_MAX_TRACKS * NFD_TRACK_SLOTS * NFD_SECTOR_HDR);
    ret = bdrv_pread(bs->file, NFD_TABLE_OFF,
                     NFD_MAX_TRACKS * NFD_TRACK_SLOTS * NFD_SECTOR_HDR,
                     table, 0);
    if (ret < 0) {
        error_setg(errp, "nfd: cannot read sector table");
        goto fail;
    }

    for (i = 0; i < NFD_MAX_TRACKS; i++) {
        NFDTrack *t = &s->tracks[i];

        t->sectors = g_new0(NFDSector, NFD_TRACK_SLOTS);
        t->bytes = 0;

        for (j = 0; j < NFD_TRACK_SLOTS; j++) {
            const uint8_t *e = table + ((size_t)i * NFD_TRACK_SLOTS + j) *
                               NFD_SECTOR_HDR;
            NFDSector *sec;

            if (e[0] == 0xff) {
                continue;
            }
            if (e[3] > NFD_MAX_SIZE_CODE) {
                error_setg(errp, "nfd: track %d sector %d has size code %d",
                           i, j, e[3]);
                goto fail;
            }
            if (data_off + (128u << e[3]) > file_len) {
                error_setg(errp, "nfd: sector data runs past the end of file");
                goto fail;
            }
            /*
             * The C/H fields of a descriptor are not reliable (T98-NEXT
             * keeps whatever the read reported); the table position gives
             * the track, so derive C/H from it.
             */
            sec = &t->sectors[t->n_sectors++];
            sec->c = i / s->heads;
            sec->h = i % s->heads;
            sec->r = e[2];
            sec->n = e[3];
            sec->status = e[6];
            sec->deleted = e[5] != 0;
            sec->logical_size = 128u << e[3];
            sec->offset = data_off;
            sec->voffset = t->bytes;
            t->bytes += sec->logical_size;
            data_off += sec->logical_size;
        }
        if (t->n_sectors > 0) {
            last_track = i;
            max_bytes = MAX(max_bytes, t->bytes);
        }
    }

    if (last_track < 0) {
        error_setg(errp, "nfd: image contains no sectors");
        ret = -EINVAL;
        goto fail;
    }

    /* The first sector's size decides how the controller classifies it. */
    s->media = 0x10;
    for (i = 0; i <= last_track; i++) {
        if (s->tracks[i].n_sectors > 0) {
            s->media = s->tracks[i].sectors[0].logical_size == 1024 ?
                       0x20 : 0x10;
            break;
        }
    }
    s->cylinders = last_track / s->heads + 1;
    s->slot_size = ROUND_UP(max_bytes, 512);
    bs->total_sectors = (uint64_t)s->cylinders * s->heads * s->slot_size / 512;

    g_free(table);
    qemu_co_mutex_init(&s->lock);
    return 0;

fail:
    g_free(table);
    nfd_free_tracks(s);
    return ret;
}

static void nfd_refresh_limits(BlockDriverState *bs, Error **errp)
{
    bs->bl.request_alignment = BDRV_SECTOR_SIZE;
}

static int coroutine_fn GRAPH_RDLOCK
nfd_co_preadv(BlockDriverState *bs, int64_t offset, int64_t bytes,
              QEMUIOVector *qiov, BdrvRequestFlags flags)
{
    BDRVNFDState *s = bs->opaque;
    int64_t done = 0;
    int ret = 0;

    qemu_co_mutex_lock(&s->lock);

    while (done < bytes) {
        int64_t pos = offset + done;
        int tidx = pos / s->slot_size;
        uint32_t within = pos % s->slot_size;
        int64_t n = MIN((int64_t)s->slot_size - within, bytes - done);
        const NFDTrack *t = tidx < NFD_MAX_TRACKS ? &s->tracks[tidx] : NULL;
        const NFDSector *sec = NULL;
        int i;

        for (i = 0; t && i < t->n_sectors; i++) {
            const NFDSector *c = &t->sectors[i];

            if (within >= c->voffset && within < c->voffset + c->logical_size) {
                sec = c;
                break;
            }
        }

        if (sec) {
            uint32_t rel = within - sec->voffset;

            n = MIN(n, (int64_t)sec->logical_size - rel);
            while (n > 0) {
                uint8_t bounce[512];
                int chunk = MIN(n, (int64_t)sizeof(bounce));

                ret = bdrv_co_pread(bs->file, sec->offset + rel, chunk,
                                    bounce, 0);
                if (ret < 0) {
                    goto out;
                }
                qemu_iovec_from_buf(qiov, done, bounce, chunk);
                done += chunk;
                rel += chunk;
                n -= chunk;
            }
        }

        if (n > 0) {
            qemu_iovec_memset(qiov, done, 0, n);
            done += n;
        }
    }

out:
    qemu_co_mutex_unlock(&s->lock);
    return ret;
}

static void nfd_close(BlockDriverState *bs)
{
    nfd_free_tracks(bs->opaque);
}

static BlockDriver bdrv_nfd = {
    .format_name         = "nfd",
    .instance_size       = sizeof(BDRVNFDState),
    .bdrv_probe          = nfd_probe,
    .bdrv_open           = nfd_open,
    .bdrv_child_perm     = bdrv_default_perms,
    .bdrv_refresh_limits = nfd_refresh_limits,
    .bdrv_co_preadv      = nfd_co_preadv,
    .bdrv_close          = nfd_close,
    .is_format           = true,
};

/* ---- layout access for the PC-98 floppy controller ---- */

bool bdrv_is_nfd(BlockDriverState *bs)
{
    return bs && bs->drv == &bdrv_nfd;
}

int bdrv_nfd_get_geometry(BlockDriverState *bs, D88Geometry *geo)
{
    BDRVNFDState *s;

    if (!bdrv_is_nfd(bs)) {
        return -EINVAL;
    }
    s = bs->opaque;
    geo->media = s->media;
    geo->heads = s->heads;
    geo->cylinders = s->cylinders;
    return 0;
}

int bdrv_nfd_track_sectors(BlockDriverState *bs, int tidx)
{
    BDRVNFDState *s;

    if (!bdrv_is_nfd(bs) || tidx < 0 || tidx >= NFD_MAX_TRACKS) {
        return -EINVAL;
    }
    s = bs->opaque;
    return s->tracks[tidx].n_sectors;
}

int bdrv_nfd_track_bytes(BlockDriverState *bs, int tidx)
{
    BDRVNFDState *s;

    if (!bdrv_is_nfd(bs) || tidx < 0 || tidx >= NFD_MAX_TRACKS) {
        return -EINVAL;
    }
    s = bs->opaque;
    return s->tracks[tidx].bytes;
}

int bdrv_nfd_sector_info(BlockDriverState *bs, int tidx, int idx,
                         D88SectorInfo *info)
{
    BDRVNFDState *s;
    const NFDSector *sec;

    if (!bdrv_is_nfd(bs) || tidx < 0 || tidx >= NFD_MAX_TRACKS) {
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
    info->deleted = sec->deleted;
    info->status = sec->status;
    info->voffset = (int64_t)tidx * s->slot_size + sec->voffset;
    return 0;
}

int bdrv_nfd_find_sector(BlockDriverState *bs, int tidx, int c, int h, int r)
{
    BDRVNFDState *s;
    const NFDTrack *t;
    int i, by_r = -1;

    if (!bdrv_is_nfd(bs) || tidx < 0 || tidx >= NFD_MAX_TRACKS) {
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

static void bdrv_nfd_init(void)
{
    bdrv_register(&bdrv_nfd);
}

block_init(bdrv_nfd_init);
