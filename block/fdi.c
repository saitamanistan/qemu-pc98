/*
 * QEMU Block driver for FDI disk images (Anex86 PC-98 floppy images)
 *
 * Proof of concept: read-only support, companion to the D88 driver,
 * so FDI images can be attached directly:
 *
 *   -drive file=disk.fdi,if=floppy,format=fdi,readonly=on
 *
 * The FDI format (Anex86) is a small header followed by a raw
 * C/H/S-ordered data segment with uniform geometry:
 *
 *   Header, all fields uint32 LE:
 *     0x00  reserved (must be 0)
 *     0x04  FDD type (0x90 = 1.2 MB 2HD, 0x30/0xb0 = 1.44 MB 2HD,
 *                     0x10 = 640 KB/720 KB 2DD, 0x50/0xd0 = 320 KB 2D,
 *                     0x70/0xf0 = 640 KB 2DD)
 *     0x08  header size in bytes (32 minimum, 4096 in Anex86 files;
 *           any comment area lives between the 32-byte fixed part
 *           and the data segment)
 *     0x0c  data segment size in bytes
 *           (header size + data size = file size)
 *     0x10  bytes per sector
 *     0x14  sectors per track
 *     0x18  heads (surfaces)
 *     0x1c  cylinders
 *
 * Reads are forwarded to the file child at header_size + offset.
 */

#include "qemu/osdep.h"
#include "qapi/error.h"
#include "block/block-io.h"
#include "block/block_int.h"
#include "qemu/module.h"
#include "qemu/bswap.h"

#define FDI_HDR_SIZE 32

typedef struct BDRVFdiState {
    int64_t header_size;
} BDRVFdiState;

static int fdi_probe(const uint8_t *buf, int buf_size, const char *filename)
{
    uint32_t reserved, header_size, data_size;
    uint32_t secsize, spt, heads, cyls;

    if (buf_size < FDI_HDR_SIZE) {
        return 0;
    }
    reserved    = le32_to_cpu(*(uint32_t *)(buf + 0x00));
    header_size = le32_to_cpu(*(uint32_t *)(buf + 0x08));
    data_size   = le32_to_cpu(*(uint32_t *)(buf + 0x0c));
    secsize     = le32_to_cpu(*(uint32_t *)(buf + 0x10));
    spt         = le32_to_cpu(*(uint32_t *)(buf + 0x14));
    heads       = le32_to_cpu(*(uint32_t *)(buf + 0x18));
    cyls        = le32_to_cpu(*(uint32_t *)(buf + 0x1c));

    if (reserved != 0) {
        return 0;
    }
    if (header_size < FDI_HDR_SIZE || header_size > 1024 * 1024) {
        return 0;
    }
    if (secsize == 0 || secsize > 8192 || spt == 0 || spt > 64 ||
        heads == 0 || heads > 2 || cyls == 0 || cyls > 255) {
        return 0;
    }
    /* geometry and data size must agree */
    if ((uint64_t)cyls * heads * spt * secsize != data_size) {
        return 0;
    }
    return 2;
}

static int fdi_open(BlockDriverState *bs, QDict *options, int flags,
                    Error **errp)
{
    BDRVFdiState *s = bs->opaque;
    uint8_t hdr[FDI_HDR_SIZE];
    uint32_t header_size, data_size, secsize, spt, heads, cyls;
    int64_t file_len;
    int ret;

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

    ret = bdrv_pread(bs->file, 0, FDI_HDR_SIZE, hdr, 0);
    if (ret < 0) {
        error_setg(errp, "fdi: cannot read header");
        return ret;
    }

    header_size = le32_to_cpu(*(uint32_t *)(hdr + 0x08));
    data_size   = le32_to_cpu(*(uint32_t *)(hdr + 0x0c));
    secsize     = le32_to_cpu(*(uint32_t *)(hdr + 0x10));
    spt         = le32_to_cpu(*(uint32_t *)(hdr + 0x14));
    heads       = le32_to_cpu(*(uint32_t *)(hdr + 0x18));
    cyls        = le32_to_cpu(*(uint32_t *)(hdr + 0x1c));

    if (header_size < FDI_HDR_SIZE) {
        error_setg(errp, "fdi: header size %u too small", header_size);
        return -EINVAL;
    }
    if (secsize == 0 || spt == 0 || heads == 0 || cyls == 0) {
        error_setg(errp, "fdi: zero geometry field (secsize=%u spt=%u "
                   "heads=%u cyls=%u)", secsize, spt, heads, cyls);
        return -EINVAL;
    }
    if ((uint64_t)cyls * heads * spt * secsize != data_size) {
        error_setg(errp, "fdi: geometry does not match data size "
                   "(%u * %u * %u * %u != %u)",
                   cyls, heads, spt, secsize, data_size);
        return -EINVAL;
    }
    file_len = bdrv_getlength(bs->file->bs);
    if (file_len >= 0 && file_len < (int64_t)header_size + data_size) {
        error_setg(errp, "fdi: file truncated (need %" PRIu32 " bytes)",
                   header_size + data_size);
        return -EINVAL;
    }
    if (data_size % 512) {
        error_setg(errp, "fdi: data size %u not a multiple of 512",
                   data_size);
        return -EINVAL;
    }

    s->header_size = header_size;
    bs->total_sectors = data_size / 512;
    return 0;
}

static void fdi_refresh_limits(BlockDriverState *bs, Error **errp)
{
    bs->bl.request_alignment = BDRV_SECTOR_SIZE; /* No sub-sector I/O */
}

static int coroutine_fn GRAPH_RDLOCK
fdi_co_preadv(BlockDriverState *bs, int64_t offset, int64_t bytes,
              QEMUIOVector *qiov, BdrvRequestFlags flags)
{
    BDRVFdiState *s = bs->opaque;

    return bdrv_co_preadv(bs->file, offset + s->header_size, bytes,
                          qiov, flags);
}

static BlockDriver bdrv_fdi = {
    .format_name         = "fdi",
    .instance_size       = sizeof(BDRVFdiState),
    .bdrv_probe          = fdi_probe,
    .bdrv_open           = fdi_open,
    .bdrv_child_perm     = bdrv_default_perms,
    .bdrv_refresh_limits = fdi_refresh_limits,
    .bdrv_co_preadv      = fdi_co_preadv,
    .is_format           = true,
};

static void bdrv_fdi_init(void)
{
    bdrv_register(&bdrv_fdi);
}

block_init(bdrv_fdi_init);
