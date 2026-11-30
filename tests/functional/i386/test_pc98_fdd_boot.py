#!/usr/bin/env python3
#
# SPDX-License-Identifier: GPL-2.0-or-later
#
"""PC-98 floppy IPL boot tests."""

import struct
import subprocess
import time
import unittest

from qemu_test import QemuSystemTest


class PC98FddBootTest(QemuSystemTest):
    # Exit through isa-debug-exit with value 0x2a.  In particular, bytes
    # 510-511 remain zero: PC-98 firmware does not require the IBM PC 55AA
    # marker.
    IPL = bytes.fromhex('ba0105b82a00effaf4ebfc')
    DEBUG_EXIT_STATUS = (0x2a << 1) | 1

    # IPL that proves it ran by writing magic words at physical 0x70000,
    # then halts: mov ax,0x7000; mov ds,ax; mov word [0],0xb007;
    # mov word [2],0x9801; cli; hlt; jmp hlt
    MAGIC_IPL = bytes.fromhex(
        'b800708ed8c706000007b0c70602000198faf4ebfd')
    MAGIC_ADDR = 0x70000
    BIOS_CRT_MODE = 0x053c
    BIOS_BOOT_DEVICE = 0x0584

    def boot_floppy(self, name, size, fmt='raw'):
        image = self.scratch_file(name)
        with open(image, 'wb') as floppy:
            floppy.truncate(size)
            floppy.write(self.IPL)
        self.run_boot(image, fmt)

    def run_boot(self, image, fmt):
        proc = subprocess.run(
            [self.qemu_bin,
             '-M', 'pc9821',
             '-accel', 'tcg',
             '-display', 'none',
             '-monitor', 'none',
             '-serial', 'none',
             '-boot', 'a',
             '-device', 'isa-debug-exit,iobase=0x501,iosize=0x2',
             '-drive', f'if=floppy,format={fmt},readonly=on,file={image}'],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=10,
            check=False)

        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         'PC-98 IPL was not executed:\n' + proc.stdout)

    def make_d88(self, name, media, cyls, spt, ncode):
        """Build a minimal D88 image whose track 0 sector 1 is the IPL.

        media is the D88 media byte (0x10 = 2DD, 0x20 = 2HD); the
        geometry comes from the sector headers, as on real disks.
        """
        sector_size = 128 << ncode
        header_size = 688
        offsets = []
        tracks = []
        pos = header_size
        for c in range(cyls):
            for h in range(2):
                track = bytearray()
                for r in range(1, spt + 1):
                    data = bytearray(sector_size)
                    if c == 0 and h == 0 and r == 1:
                        data[0:len(self.IPL)] = self.IPL
                    hdr = (bytes([c, h, r, ncode]) +
                           struct.pack('<H', spt) +
                           bytes([0x40, 0, 0]) + b'\x00' * 5 +
                           struct.pack('<H', sector_size))
                    track += hdr + data
                offsets.append(pos)
                pos += len(track)
                tracks.append(bytes(track))
        while len(offsets) < 164:
            offsets.append(0)
        hdr = bytearray(header_size)
        hdr[0:9] = b'QTEST-D88'
        hdr[0x1a] = media
        struct.pack_into('<I', hdr, 0x1c, pos)
        for i, off in enumerate(offsets):
            struct.pack_into('<I', hdr, 0x20 + 4 * i, off)
        image = self.scratch_file(name)
        with open(image, 'wb') as f:
            f.write(hdr)
            for t in tracks:
                f.write(t)
        return image

    def test_1200k_ipl_without_ibmpc_signature(self):
        self.boot_floppy('pc98-1200k.img', 2 * 80 * 15 * 512)

    def test_1232k_native_ipl_without_ibmpc_signature(self):
        self.boot_floppy('pc98-1232k.img', 2 * 77 * 8 * 1024)

    def test_1440k_ipl_without_ibmpc_signature(self):
        self.boot_floppy('pc98-1440k.img', 2 * 80 * 18 * 512)

    def make_fdi(self, name, cyls=77, heads=2, spt=8, secsize=1024):
        """Build a minimal Anex86 FDI image whose first sector is the IPL."""
        header_size = 4096
        data_size = cyls * heads * spt * secsize
        hdr = bytearray(header_size)
        struct.pack_into('<I', hdr, 0x08, header_size)
        struct.pack_into('<I', hdr, 0x0c, data_size)
        struct.pack_into('<I', hdr, 0x10, secsize)
        struct.pack_into('<I', hdr, 0x14, spt)
        struct.pack_into('<I', hdr, 0x18, heads)
        struct.pack_into('<I', hdr, 0x1c, cyls)
        image = self.scratch_file(name)
        with open(image, 'wb') as f:
            f.write(hdr)
            f.write(self.IPL)
            f.truncate(header_size + data_size)
        return image

    def test_fdi_2hd_ipl(self):
        image = self.make_fdi('pc98-2hd.fdi')
        self.run_boot(image, 'fdi')

    def test_d88_2hd_ipl(self):
        image = self.make_d88('pc98-2hd.d88', 0x20, 77, 8, 3)
        self.run_boot(image, 'd88')

    @unittest.expectedFailure
    def test_d88_2dd_ipl(self):
        # The compatibility BIOS has no 2DD (256 byte x 16) boot path:
        # its floppy boot tries the 1.44 MB and 1 MB interfaces only.
        # This test is the specification for adding one.
        image = self.make_d88('pc98-2dd.d88', 0x10, 80, 16, 1)
        self.run_boot(image, 'd88')

    def test_post_state_and_boot_device(self):
        # Boot a raw 2HD image whose IPL writes magic words and halts,
        # then check the firmware's side of the contract through QMP:
        # POST stored CRT_MODE = 0x84, the IPL ran, and the boot
        # device cell records the 1 MB interface (0x90).
        image = self.scratch_file('pc98-post.img')
        with open(image, 'wb') as floppy:
            floppy.truncate(2 * 77 * 8 * 1024)
            floppy.write(self.MAGIC_IPL)

        self.set_machine('pc9821')
        self.vm.add_args('-drive',
                         f'if=floppy,format=raw,readonly=on,file={image}')
        self.vm.launch()

        def xp_byte(addr):
            res = self.vm.cmd('human-monitor-command',
                              command_line=f'xp /1xb 0x{addr:x}')
            return int(res.split(':')[1].strip(), 16)

        def xp_dword(addr):
            res = self.vm.cmd('human-monitor-command',
                              command_line=f'xp /1xw 0x{addr:x}')
            return int(res.split(':')[1].strip(), 16)

        deadline = time.time() + 30
        magic = crt_mode = boot_dev = 0
        while time.time() < deadline:
            magic = xp_dword(self.MAGIC_ADDR)
            if magic == 0x9801b007:
                crt_mode = xp_byte(self.BIOS_CRT_MODE)
                boot_dev = xp_byte(self.BIOS_BOOT_DEVICE)
                break
            time.sleep(0.5)

        self.assertEqual(magic, 0x9801b007)
        self.assertEqual(crt_mode, 0x84)
        self.assertEqual(boot_dev, 0x90)
        self.vm.shutdown()


if __name__ == '__main__':
    QemuSystemTest.main()
