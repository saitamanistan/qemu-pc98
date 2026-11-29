#!/usr/bin/env python3
#
# SPDX-License-Identifier: GPL-2.0-or-later
#
"""PC-98 floppy IPL boot tests."""

import subprocess

from qemu_test import QemuSystemTest


class PC98FddBootTest(QemuSystemTest):
    # Exit through isa-debug-exit with value 0x2a.  In particular, bytes
    # 510-511 remain zero: PC-98 firmware does not require the IBM PC 55AA
    # marker.
    IPL = bytes.fromhex('ba0105b82a00effaf4ebfc')
    # INT 18h AH=09h key-data checks for the compatibility BIOS: the JIS
    # shifted table (Shift+'-'='=', Shift+'^'='`', Shift+'@'='~',
    # Shift+'0'='0', Shift+'a'='A') and Ctrl+XFER=B500h.  Exits 0x2a on
    # success and 0x2b on the first mismatch.  The debug-exit value is
    # written with an 8-bit OUT so the low byte is exactly 0x2a/0x2b.
    KEY_IPL = bytes.fromhex(
        '31c08ed8'
        'b00bb301b409cd183c3d7544'
        'b00cb301b409cd183c607538'
        'b01ab301b409cd183c7e752c'
        'b00ab301b409cd183c307520'
        'b01db301b409cd183c417514'
        'b035b310b409cd183d00b57507'
        'b02aba0105eef4'
        'b02bba0105eef4')
    DEBUG_EXIT_STATUS = (0x2a << 1) | 1

    def boot_floppy(self, name, size, ipl=None):
        image = self.scratch_file(name)
        with open(image, 'wb') as floppy:
            floppy.truncate(size)
            floppy.write(ipl or self.IPL)

        proc = subprocess.run(
            [self.qemu_bin,
             '-M', 'pc9821',
             '-accel', 'tcg',
             '-display', 'none',
             '-monitor', 'none',
             '-serial', 'none',
             '-boot', 'a',
             '-device', 'isa-debug-exit,iobase=0x501,iosize=0x2',
             '-drive', f'if=floppy,format=raw,readonly=on,file={image}'],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=10,
            check=False)

        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         'PC-98 IPL did not report success:\n' + proc.stdout)

    def test_1200k_ipl_without_ibmpc_signature(self):
        self.boot_floppy('pc98-1200k.img', 2 * 80 * 15 * 512)

    def test_1232k_native_ipl_without_ibmpc_signature(self):
        self.boot_floppy('pc98-1232k.img', 2 * 77 * 8 * 1024)

    def test_1440k_ipl_without_ibmpc_signature(self):
        self.boot_floppy('pc98-1440k.img', 2 * 80 * 18 * 512)

    def test_compat_bios_int18h_key_data(self):
        # Exercise the firmware's INT 18h AH=09h key-data service, which
        # is the same translation the keyboard IRQ uses for the BIOS key
        # queue.  This needs no guest operating system or FEP, so a plain
        # IPL can check the JIS shift table and Ctrl+XFER in isolation.
        self.boot_floppy('pc98-bios-kbd.img', 2 * 80 * 15 * 512,
                         ipl=self.KEY_IPL)


if __name__ == '__main__':
    QemuSystemTest.main()
