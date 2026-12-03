#!/usr/bin/env python3
#
# SPDX-License-Identifier: GPL-2.0-or-later
#
"""PC-98 floppy IPL boot tests."""

import socket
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
    # INT 18h AH=0Ah (25 rows, 80 columns, vertical-line attributes), then
    # write 'S' to the status-row page (A000:1F14 / A200:1F14) and a space
    # to the page-0 last row (A000:0F14 / A200:0F14).  With the 24+1
    # partition the bottom screen row comes from 1F00h; without it the
    # same row comes from 0F00h and stays blank.  The two-page text VRAM
    # layout and the 1F00h status row are documented in the PC-9801
    # Programmer's Bible; np21w's maketext.c renders the same mapping.
    STATUS_IPL = bytes.fromhex(
        'b40a30c0cd18'
        'b800a08ec0bf141fb85300ab'
        'b800a28ec0bf141fb0e1aa'
        'b800a08ec0bf140fb82000ab'
        'b800a28ec0bf140fb0e1aa'
        'fbf4ebfc')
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
    # INT 18h AH=0Ah, then a box top edge in TVRAM row 2: corner 99h,
    # four 95h horizontal rules, corner 98h, all with attribute E1h.
    # The PC-98 graphic characters 80h-9Fh are synthesized by
    # makefont.py; if they generate blank, the whole edge vanishes.
    GRAPHIC_IPL = bytes.fromhex(
        'b40a30c0cd18'
        'b800a08ec0bf4001'
        'b89900abb89500abb89500abb89500abb89500abb89800ab'
        'b800a28ec0bf4001'
        'b8e100abb8e100abb8e100abb8e100abb8e100abb8e100ab'
        'faf4ebfc')


    # IPL for the positional-read test: INT 1Bh INITIALIZE with the
    # SEEK bit (AH=10h, CL=1), then a read (AH=46h) whose C byte is 0
    # and whose head is selected by AL bit 2 (AL=94h, DH=1).  It
    # exits 0x2a when the buffer at 1500:0000 starts with "POSMAGIC"
    # and 0x2b otherwise.  Assembled from positional-ipl.S (kept with
    # the qemu-pc98 working notes); 89 bytes.
    POS_IPL = bytes.fromhex(
        'fa31c08ed0bc007cfbb410b090b101cd1b'
        '7235b800158ec031edbb0004b503b100'
        'b601b201b446b094cd1b721b84e475170'
        'e1fbe510031ffb90800f3a67509ba0105'
        'b82a00effaf4ba0105b82b00effaf4'
        '504f534d41474943')

    # IPL for the legacy-class test: set the floppy mode with
    # AH=0Eh under the legacy 640-KiB device class (AL=5Fh) and
    # check the 2DD mode byte at 05CAh, recalibrate with AL=00h,
    # then read (1,0,1) with AH=56h/AL=00h and verify the sector
    # starts with "LEGACY98".  Exits 0x2a on success, 0x2b on any
    # failure.  Assembled from legacy-ipl.S (kept with the qemu-pc98
    # working notes); 114 bytes.
    LEGACY_IPL = bytes.fromhex(
        'fa31c08ed0bc007c8ed8b85f0ecd1b72'
        '5084e4754c803eca05fe7545b80007cd'
        '1b723e84e4753ab800158ec031edbb00'
        '01b501b101b600b201b80056cd1b7221'
        '84e4751d31f6bf6a00b908002e8a0526'
        '3804750d4647e2f4ba0105b82a00effa'
        'f4ba0105b82b00effaf44c4547414359'
        '3938')

    # IPL for the fixed-disk boot tests: the IDE option ROM's boot
    # entry requires the "IPL1" signature at offset 4 of the first
    # sector; the code after it exits 0x2a via isa-debug-exit.
    IDE_IPL = bytes.fromhex('eb06000049504c31ba0105b82a00effaf4ebfc')

    # INT 18h AH=0Ah, fill a buffer at 0900:0000 with a size word and
    # a 32-byte box-outline pattern, register it as gaiji 7621h via
    # AH=1Ah, read it back via AH=14h into 0900:0100, then display the
    # character (two TVRAM cells) in row 2 with attribute E1h.
    GAIJI_IPL = bytes.fromhex(
        '8cc88ed88ed0bc00'
        '0fb40ab030cd18b8'
        '00098ec031ff26c7'
        '0502028d365c0083'
        'c702b92000f3a4b4'
        '1aba2176bb000931'
        'c9cd18b414ba2176'
        'bb0009b90001cd18'
        'b800a08ec0bf4001'
        'b85621ababb800a2'
        '8ec0bf4001b8e100'
        'ababfaf4ffff8001'
        '8001800180018001'
        '8001800180018001'
        '8001800180018001'
        '8001ffff')

    # IPL for the memory-switch test: read the switch byte
    # published at A3FEEh (ES=A000h, offset 3FEEh) and exit 0x2a
    # when it is 08h (the expansion sound board in use), 0x2b
    # otherwise.
    MEMSW_IPL = bytes.fromhex(
        'fab800a08ec026a0ee3f3c08750b'
        'ba0105b82a00effaf4ebfc'
        'ba0105b82b00effaf4ebfc')

    # IPL for the SSG I/O-port test: select mixer register 7 and
    # write 3Fh (tone/noise off, both I/O ports configured as input),
    # then read port A (register 0Eh) and port B (register 0Fh)
    # through the sound board ports 188h/18Ah.  With nothing wired
    # to the ports the pin levels idle at the pulled-up FFh; the IPL
    # exits 0x2a when both reads return FFh and 0x2b otherwise.
    SSG_IPL = bytes.fromhex(
        "faba8801b007eeba8a01b03fee"
        "ba8801b00eeeba8a01ec3cff7519"
        "ba8801b00feeba8a01ec3cff750b"
        "ba0105b82a00effaf4ebfc"
        "ba0105b82b00effaf4ebfc")
    # IPL for the floppy unit-map test: POST publishes the map of
    # attached floppy units at 055Ch.  The IPL exits 0x2a when the
    # byte equals the expected map patched in at offset 9, and 0x2b
    # otherwise.
    UNITMAP_IPL = bytes.fromhex(
        'fa31c08ed8803e5c0503750b'
        'ba0105b82a00effaf4ebfc'
        'ba0105b82b00effaf4ebfc')

    # IPL for the analog-palette test: clear the text pages, switch
    # the display on, select the full 640x400 colour graphics area
    # through the firmware (INT 18h AH=42h with CH=C0h, then AH=40h
    # to start the graphics layer; AH=42h also selects the analog
    # palette mode), program palette entry 7 to (7,7,7), entry 15
    # to (15,15,15) and entry 4 to (R,G,B) = (3,5,6) through the
    # palette ports A8h-AEh, then fill three horizontal bands
    # through the plane windows: rows 0-49 with index 7 (planes
    # B/R/G), rows 50-99 with index 15 (planes B/R/G/E), rows
    # 100-149 with index 4 (plane G only).  Assembled from
    # palette-ipl.S (kept with the qemu-pc98 working notes);
    # 219 bytes.
    PALETTE_IPL = bytes.fromhex(
        'fa31c08ed88ed0bc007cfb'
        'b800a08ec031ffb9001031c0f3ab'
        'b800a28ec031ffb9001031c0f3ab'
        'b00fe668b442b900c0cd18'
        'b440cd18b001e66a'
        'b007e6a8b007e6aae6ace6ae'
        'b00fe6a8b00fe6aae6ace6ae'
        'b004e6a8b005e6aab003e6acb006e6ae'
        'b800a88ec031ffb9a00fb0fff3aa'
        'b800b08ec031ffb9a00fb0fff3aa'
        'b800b88ec031ffb9a00fb0fff3aa'
        'b800a88ec0bfa00fb9a00fb0fff3aa'
        'b800b08ec0bfa00fb9a00fb0fff3aa'
        'b800b88ec0bfa00fb9a00fb0fff3aa'
        'b800e08ec0bfa00fb9a00fb0fff3aa'
        'b800b88ec0bf401fb9a00fb0fff3aa'
        'faf4ebfd')

    # IPL for the palette readback test: the same setup and palette
    # programming as PALETTE_IPL (entry 7 to (7,7,7), entry 4 to
    # (G,R,B) = (5,3,6)), then read both entries back through the
    # palette ports A8h-AEh and exit 0x2a only if every component
    # matches what was stored; 0x2b on the first mismatch.
    PALETTE_READBACK_IPL = bytes.fromhex(
        'fa31c08ed88ed0bc007cfb'
        'b800a08ec031ffb9001031c0f3ab'
        'b800a28ec031ffb9001031c0f3ab'
        'b00fe668b442b900c0cd18'
        'b440cd18b001e66a'
        'b007e6a8b007e6aae6ace6ae'
        'b004e6a8b005e6aab003e6acb006e6ae'
        'b007e6a8e4aa3c07752d'
        'e4ac3c077527'
        'e4ae3c077521'
        'b004e6a8e4aa3c057517'
        'e4ac3c037511'
        'e4ae3c06750b'
        'ba0105b82a00effaf4ebfc'
        'ba0105b82b00effaf4ebfc')

    # IPL for the display mode-switch test: the PALETTE_IPL setup
    # and its rows 0-49 band fill in 16-colour analog mode, then
    # select 256-colour mode through the mode flip-flop at port 6Ah
    # (flip-flop 03h enables the write mask, flip-flop 10h selects
    # the 256-colour mode), program palette entry 100 to the 8-bit
    # colour (R,G,B) = (200,100,50), and fill the packed
    # framebuffer through the A800h window: rows 0-49 with bank 0
    # selected at E0004h, rows 110-149 with bank 2 selected (the
    # window offset of row 110 within bank 2 is 4864).
    MODE256_IPL = bytes.fromhex(
        'fa31c08ed88ed0bc007cfb'
        'b800a08ec031ffb9001031c0f3ab'
        'b800a28ec031ffb9001031c0f3ab'
        'b00fe668b442b900c0cd18'
        'b440cd18b001e66a'
        'b007e6a8b007e6aae6ace6ae'
        'b00fe6a8b00fe6aae6ace6ae'
        'b004e6a8b005e6aab003e6acb006e6ae'
        'b800a88ec031ffb9a00fb0fff3aa'
        'b800b08ec031ffb9a00fb0fff3aa'
        'b800b88ec031ffb9a00fb0fff3aa'
        'b007e66ab021e66a'
        'b064e6a8b064e6aab0c8e6acb032e6ae'
        'b800e08ec0bf0400b80000268905'
        'b800a88ec031ffb9007db064f3aa'
        'b800e08ec0bf0400b80200268905'
        'b800a88ec0bf0013b90064b064f3aa'
        'faf4ebfd')

    # IPL for the BASIC boot test: copy a small resident program
    # (embedded at offset 1Eh) to segment 1200h, then far-jump to
    # the ROM BASIC area entry E800:0002.  The program's load image
    # starts with a vector registration table that registers its
    # INT C6h and INT B4h handlers, and the handlers walk the
    # firmware through the boot sequence: service 002Dh (answering
    # file count 2 in AL), INT B4h with BP = 1D00h, service 002Eh
    # with the count stored at 0504h, and service 0000h, which
    # exits 0x2a.  Any state mismatch exits 0x2b.  Assembled from
    # basicboot-ipl.S (kept with the qemu-pc98 working notes);
    # 192 bytes.
    BASIC_IPL = bytes.fromhex(
        'fa31c08ed0bc007c0e1fbe1e00b800128ec031ffb9a200f3a4ea020000e802000000c6000c00'
        'b400890083ff2d740b83ff2e744b85ff745deb7b8cd883f86075748cc083f860756d8cd083f8'
        '6075661e31c08ed8a1180383f80c7558a11a033d00127550a00005a82074491f813e00140010'
        '7541813e101400167539b002cf2e803ebf0001752e803e04050275272ec606bf0002cf2e803e'
        'bf00027518ba0105b82a00eff4ebfd81fd001d75082ec606bf0001cf1fba0105b82b00eff4eb'
        'fd00')

    # IPL that proves it ran by writing magic words at physical 0x70000,
    # then halts: mov ax,0x7000; mov ds,ax; mov word [0],0xb007;
    # mov word [2],0x9801; cli; hlt; jmp hlt
    MAGIC_IPL = bytes.fromhex(
        'b800708ed8c706000007b0c70602000198faf4ebfd')
    MAGIC_ADDR = 0x70000
    BIOS_CRT_MODE = 0x053c
    BIOS_BOOT_DEVICE = 0x0584

    def boot_floppy(self, name, size, fmt='raw', ipl=None):
        image = self.scratch_file(name)
        with open(image, 'wb') as floppy:
            floppy.truncate(size)
            floppy.write(ipl or self.IPL)
        self.run_boot(image, fmt)

    def boot_proc(self, image, fmt, machine='pc9821'):
        return subprocess.run(
            [self.qemu_bin,
             '-M', machine,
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

    def run_boot(self, image, fmt):
        proc = self.boot_proc(image, fmt)

        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         'PC-98 IPL did not report success:\n' + proc.stdout)

    def boot_ide_proc(self, image, machine):
        # Mirror the launcher's fixed-disk boot: both floppy drives
        # attached empty and read-only, the image on IDE index 0,
        # and no -boot flag (the firmware boot order decides).
        return subprocess.run(
            [self.qemu_bin,
             '-M', machine,
             '-accel', 'tcg',
             '-display', 'none',
             '-monitor', 'none',
             '-serial', 'none',
             '-device', 'isa-debug-exit,iobase=0x501,iosize=0x2',
             '-drive', 'if=floppy,unit=0,readonly=on',
             '-drive', 'if=floppy,unit=1,readonly=on',
             '-drive', f'if=ide,index=0,format=raw,file={image}'],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=10,
            check=False)

    def make_ide_image(self, name):
        image = self.scratch_file(name)
        with open(image, 'wb') as disk:
            disk.truncate(20 * 1024 * 1024)
            disk.write(self.IDE_IPL)
        return image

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

    def test_d88_2dd_ipl(self):
        # 2DD (256 byte x 16) IPL boot through the D88 driver; the BIOS
        # gained a 256-byte-sector boot path with the floppy-format work.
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

    @staticmethod
    def _free_port():
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
            sock.bind(('127.0.0.1', 0))
            return sock.getsockname()[1]

    @staticmethod
    def _hmp_read(sock):
        buf = b''
        while not buf.rstrip().endswith(b'(qemu)'):
            chunk = sock.recv(4096)
            if not chunk:
                raise RuntimeError('HMP connection closed')
            buf += chunk
        return buf

    @classmethod
    def _hmp_connect(cls, port):
        sock = socket.create_connection(('127.0.0.1', port), timeout=5)
        sock.settimeout(5)
        cls._hmp_read(sock)
        return sock

    @staticmethod
    def _hmp_command(sock, command):
        sock.sendall(command.encode() + b'\n')
        return PC98FddBootTest._hmp_read(sock)

    @staticmethod
    def _read_ppm(path):
        with open(path, 'rb') as ppm:
            if ppm.readline().strip() != b'P6':
                raise AssertionError('unexpected screendump format')
            line = ppm.readline()
            while line.startswith(b'#'):
                line = ppm.readline()
            width, height = map(int, line.split())
            if int(ppm.readline()) != 255:
                raise AssertionError('unexpected screendump depth')
            return width, height, ppm.read(width * height * 3)

    def test_compat_bios_int18h_key_data(self):
        # Exercise the firmware's INT 18h AH=09h key-data service, which
        # is the same translation the keyboard IRQ uses for the BIOS key
        # queue.  This needs no guest operating system or FEP, so a plain
        # IPL can check the JIS shift table and Ctrl+XFER in isolation.
        self.boot_floppy('pc98-bios-kbd.img', 2 * 80 * 15 * 512,
                         ipl=self.KEY_IPL)

    def test_compat_bios_24plus1_status_row(self):
        # No guest operating system is needed.  The IPL puts 'S' in the
        # status-row page (1F00h) and a space in the page-0 last row
        # (0F00h); the bottom row of the screendump shows which one the
        # 24+1 display partition selected.
        image = self.scratch_file('pc98-status.img')
        with open(image, 'wb') as floppy:
            floppy.truncate(2 * 80 * 15 * 512)
            floppy.write(self.STATUS_IPL)
        ppm = self.scratch_file('pc98-status.ppm')
        port = self._free_port()
        proc = subprocess.Popen(
            [self.qemu_bin,
             '-M', 'pc9821',
             '-accel', 'tcg',
             '-display', 'none',
             '-serial', 'none',
             '-boot', 'a',
             '-monitor', f'tcp:127.0.0.1:{port},server=on,wait=off',
             '-drive', f'if=floppy,format=raw,readonly=on,file={image}'],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        try:
            deadline = time.time() + 10
            while True:
                try:
                    sock = self._hmp_connect(port)
                    break
                except OSError:
                    if time.time() > deadline:
                        proc.kill()
                        out = proc.communicate()[0].decode(errors='replace')
                        self.fail('HMP did not start:\n' + out)
                    time.sleep(0.25)
            try:
                time.sleep(2)
                self._hmp_command(sock,
                                  'screendump ' + ppm.replace('\\', '/'))
            finally:
                sock.close()
            width, _height, pixels = self._read_ppm(ppm)
            lit = 0
            for y in range(_height - 16, _height):
                for x in range(80, 88):
                    i = (y * width + x) * 3
                    if pixels[i] + pixels[i + 1] + pixels[i + 2] > 300:
                        lit += 1
            self.assertGreater(lit, 10,
                               'status row did not come from 1F00h')
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()


    def test_compat_font_graphic_chars(self):
        # The IPL draws a box top edge (99h, 95h x4, 98h) in text row 2.
        # With the graphic characters present the screendump shows the
        # horizontal spine and the corners' vertical stems; with the
        # range blank nothing of the edge is lit at all.
        image = self.scratch_file('pc98-graphic.img')
        with open(image, 'wb') as floppy:
            floppy.truncate(2 * 80 * 15 * 512)
            floppy.write(self.GRAPHIC_IPL)
        ppm = self.scratch_file('pc98-graphic.ppm')
        port = self._free_port()
        proc = subprocess.Popen(
            [self.qemu_bin,
             '-M', 'pc9821',
             '-accel', 'tcg',
             '-display', 'none',
             '-serial', 'none',
             '-boot', 'a',
             '-monitor', f'tcp:127.0.0.1:{port},server=on,wait=off',
             '-drive', f'if=floppy,format=raw,readonly=on,file={image}'],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        try:
            deadline = time.time() + 10
            while True:
                try:
                    sock = self._hmp_connect(port)
                    break
                except OSError:
                    if time.time() > deadline:
                        proc.kill()
                        out = proc.communicate()[0].decode(errors='replace')
                        self.fail('HMP did not start:\n' + out)
                    time.sleep(0.25)
            try:
                time.sleep(2)
                self._hmp_command(sock,
                                  'screendump ' + ppm.replace('\\', '/'))
            finally:
                sock.close()
            width, _height, pixels = self._read_ppm(ppm)
            lit = 0
            for y in range(32, 48):
                for x in range(48):
                    i = (y * width + x) * 3
                    if pixels[i] + pixels[i + 1] + pixels[i + 2] > 300:
                        lit += 1
            self.assertGreater(lit, 40,
                               'graphic characters 99h/95h/98h did not draw')
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()


    def test_compat_bios_gaiji_roundtrip(self):
        # The IPL registers a box-outline pattern as gaiji 7621h via
        # INT 18h AH=1Ah, reads it back via AH=14h into 0900:0100, and
        # displays the character in TVRAM row 2.  The read-back buffer
        # (physical 0x9100) must match the registered bytes exactly,
        # and the screendump must show the box outline.
        image = self.scratch_file('pc98-gaiji.img')
        with open(image, 'wb') as floppy:
            floppy.truncate(2 * 80 * 15 * 512)
            floppy.write(self.GAIJI_IPL)
        ppm = self.scratch_file('pc98-gaiji.ppm')
        port = self._free_port()
        proc = subprocess.Popen(
            [self.qemu_bin,
             '-M', 'pc9821',
             '-accel', 'tcg',
             '-display', 'none',
             '-serial', 'none',
             '-boot', 'a',
             '-monitor', f'tcp:127.0.0.1:{port},server=on,wait=off',
             '-drive', f'if=floppy,format=raw,readonly=on,file={image}'],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        try:
            deadline = time.time() + 10
            while True:
                try:
                    sock = self._hmp_connect(port)
                    break
                except OSError:
                    if time.time() > deadline:
                        proc.kill()
                        out = proc.communicate()[0].decode(errors='replace')
                        self.fail('HMP did not start:\n' + out)
                    time.sleep(0.25)
            try:
                time.sleep(2)
                res = self._hmp_command(
                    sock, 'xp /34bx 0x9100').decode(errors='replace')
                got = []
                for line in res.splitlines():
                    addr, sep, rest = line.strip().partition(':')
                    if not sep or len(addr) != 8:
                        continue
                    try:
                        int(addr, 16)
                    except ValueError:
                        continue
                    got += [int(tok, 16) for tok in rest.split()
                            if tok.startswith('0x')]
                self._hmp_command(sock,
                                  'screendump ' + ppm.replace('\\', '/'))
            finally:
                sock.close()
            expect = [0x02, 0x02, 0xff, 0xff] + [0x80, 0x01] * 14 + \
                [0xff, 0xff]
            self.assertEqual(got, expect,
                             'AH=14h read-back differs from AH=1Ah pattern')
            width, _height, pixels = self._read_ppm(ppm)
            lit = 0
            for y in range(28, 52):
                for x in range(16):
                    i = (y * width + x) * 3
                    if pixels[i] + pixels[i + 1] + pixels[i + 2] > 300:
                        lit += 1
            self.assertGreater(lit, 40,
                               'registered gaiji did not draw')
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()


    def make_d88_positional(self, name):
        """Build a D88 image for the positional-read test.

        1024-byte sectors, 5 per track, 2 cylinders x 2 heads.  The
        IPL sits at (0,0,1); the sector NEC semantics return for its
        seek-then-read pattern, (1,0,1), starts with POSMAGIC, while
        the CHS-addressed sector (0,1,1) and the unflipped-head
        sector (1,1,1) carry decoys.
        """
        sector_size = 1024
        header_size = 688
        payloads = {
            (0, 0, 1): self.POS_IPL,
            (0, 1, 1): b'DECOY-T0',
            (1, 0, 1): b'POSMAGIC',
            (1, 1, 1): b'DECOY-H1',
        }
        offsets = []
        tracks = []
        pos = header_size
        for c in range(2):
            for h in range(2):
                track = bytearray()
                for r in range(1, 6):
                    data = bytearray(sector_size)
                    p = payloads.get((c, h, r))
                    if p:
                        data[0:len(p)] = p
                    hdr = (bytes([c, h, r, 3]) +
                           struct.pack('<H', 5) +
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
        hdr[0x1a] = 0x20
        struct.pack_into('<I', hdr, 0x1c, pos)
        for i, off in enumerate(offsets):
            struct.pack_into('<I', hdr, 0x20 + 4 * i, off)
        image = self.scratch_file(name)
        with open(image, 'wb') as f:
            f.write(hdr)
            for t in tracks:
                f.write(t)
        return image

    def test_compat_bios_positional_read(self):
        # PC-88 derived loaders treat INT 1Bh INITIALIZE with
        # the SEEK bit (AH=10h) as a seek to CL and then read with a
        # C byte that only names the sector ID to match; the NEC
        # BIOS transfers at the seeked position with the head
        # DH XOR AL bit 2.  A BIOS that instead passes the read's
        # C/H straight to the FDC lands on a decoy sector and the
        # IPL exits 0x2b.
        image = self.make_d88_positional('pc98-positional.d88')
        self.run_boot(image, 'd88')

    def test_compat_bios_memsw_sound_byte(self):
        # The memory switches are published in the text window at
        # A3FE2h with a stride of 4; byte 3 (A3FEEh) carries the
        # expansion-board switches.  The factory default has bit 3
        # clear, memsw4=08 sets it through the compatibility alias,
        # and memsw4=0 clears it.
        image = self.scratch_file('memsw.raw')
        with open(image, 'wb') as floppy:
            floppy.truncate(1200 * 1024)
            floppy.write(self.MEMSW_IPL)
        proc = self.boot_proc(image, 'raw')
        self.assertEqual(proc.returncode, (0x2b << 1) | 1,
                         'factory MSW4 was not clear:\n' + proc.stdout)
        proc = self.boot_proc(image, 'raw', machine='pc9821,memsw4=8')
        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         'memsw4=8 did not reach the IPL:\n' + proc.stdout)
        proc = self.boot_proc(image, 'raw', machine='pc9821,memsw4=0')
        self.assertEqual(proc.returncode, (0x2b << 1) | 1,
                         'memsw4=0 did not reach the IPL:\n' + proc.stdout)

    def test_compat_bios_ssg_port_idle(self):
        # The SSG I/O ports on the sound board are inputs wired to
        # the joystick connector; with nothing attached they must
        # read back the pulled-up idle level FFh.  A core that
        # returns the (reset-cleared) output latch instead makes
        # every direction and trigger look permanently pressed.
        self.boot_floppy("ssg-idle.raw", 1200 * 1024, ipl=self.SSG_IPL)
        image = self.scratch_file("ssg-idle.raw")
        proc = subprocess.run(
            [self.qemu_bin,
             "-M", "pc9821",
             "-accel", "tcg",
             "-display", "none",
             "-monitor", "none",
             "-serial", "none",
             "-boot", "a",
             "-audiodev", "none,id=snd",
             "-device", "pc98-opna,audiodev=snd",
             "-device", "isa-debug-exit,iobase=0x501,iosize=0x2",
             "-drive", "if=floppy,format=raw,readonly=on,file=" + image],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=10,
            check=False)
        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         "SSG I/O ports did not idle at FFh:\n" + proc.stdout)
    def boot_unit_map(self, expected, second_drive):
        """Boot an IPL that checks the POST unit map at 055Ch.

        second_drive is None (nothing attached to unit 1), 'media'
        (an image attached to unit 1), or 'empty' (a drive attached
        to unit 1 with no medium inserted).
        """
        ipl = bytearray(self.UNITMAP_IPL)
        ipl[9] = expected
        image = self.scratch_file('unitmap0.img')
        with open(image, 'wb') as floppy:
            floppy.truncate(2 * 77 * 8 * 1024)
            floppy.write(ipl)
        args = [self.qemu_bin,
                '-M', 'pc9821',
                '-accel', 'tcg',
                '-display', 'none',
                '-monitor', 'none',
                '-serial', 'none',
                '-boot', 'a',
                '-device', 'isa-debug-exit,iobase=0x501,iosize=0x2',
                '-drive', 'if=floppy,unit=0,format=raw,readonly=on,'
                          f'file={image}']
        if second_drive == 'media':
            image1 = self.scratch_file('unitmap1.img')
            with open(image1, 'wb') as floppy:
                floppy.truncate(2 * 77 * 8 * 1024)
            args += ['-drive', 'if=floppy,unit=1,format=raw,readonly=on,'
                               f'file={image1}']
        elif second_drive == 'empty':
            args += ['-drive', 'if=floppy,unit=1,readonly=on']
        proc = subprocess.run(args,
                              stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT,
                              text=True,
                              timeout=10,
                              check=False)
        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         'unit map differed from expectation:\n'
                         + proc.stdout)

    def test_compat_bios_fdd_unit_map_two_drives(self):
        # With a drive attached to unit 1, POST must publish both
        # units in the map at 055Ch, whether or not a medium is
        # inserted yet; publishing a constant one-drive map leaves
        # the second drive unreachable for guests.
        self.boot_unit_map(0x03, 'media')
        self.boot_unit_map(0x03, 'empty')

    def test_compat_bios_fdd_unit_map_one_drive(self):
        # With nothing attached to unit 1 the map keeps only unit 0.
        self.boot_unit_map(0x01, None)

    def boot_palette_ppm(self, machine, ipl=None, name=None):
        """Boot the palette IPL on the given machine; return the
        screendump as (width, height, pixels)."""
        tag = name or machine
        image = self.scratch_file(f'pc98-palette-{tag}.img')
        with open(image, 'wb') as floppy:
            floppy.truncate(2 * 80 * 15 * 512)
            floppy.write(ipl or self.PALETTE_IPL)
        ppm = self.scratch_file(f'pc98-palette-{tag}.ppm')
        port = self._free_port()
        proc = subprocess.Popen(
            [self.qemu_bin,
             '-M', machine,
             '-accel', 'tcg',
             '-display', 'none',
             '-serial', 'none',
             '-boot', 'a',
             '-monitor', f'tcp:127.0.0.1:{port},server=on,wait=off',
             '-drive', f'if=floppy,format=raw,readonly=on,file={image}'],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        try:
            deadline = time.time() + 10
            while True:
                try:
                    sock = self._hmp_connect(port)
                    break
                except OSError:
                    if time.time() > deadline:
                        proc.kill()
                        out = proc.communicate()[0].decode(errors='replace')
                        self.fail('HMP did not start:\n' + out)
                    time.sleep(0.25)
            try:
                time.sleep(2)
                self._hmp_command(sock,
                                  'screendump ' + ppm.replace('\\', '/'))
            finally:
                sock.close()
            return self._read_ppm(ppm)
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()

    @staticmethod
    def _ppm_pixel(width, pixels, x, y):
        i = (y * width + x) * 3
        return pixels[i], pixels[i + 1], pixels[i + 2]

    def test_palette_machine_scale_pc9821(self):
        # Each 4-bit analog palette component expands linearly over
        # the full output range (v * 17) on both machine types: the
        # band filled with entry 7 = (7,7,7) renders mid-grey (119),
        # the entry 15 band renders full white, and entry 4 = (3,5,6)
        # keeps its relative weights.
        width, _height, pixels = self.boot_palette_ppm('pc9821')
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 25),
                         (119, 119, 119))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 75),
                         (255, 255, 255))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 125),
                         (51, 85, 102))

    @staticmethod
    def _brighten(value, percent=150):
        """Predict one component after the display-side brightness
        LUT: a gamma lift that keeps 0 at 0 and 255 at 255."""
        return int(255 * (value / 255) ** (100 / percent) + 0.5)

    def test_palette_brightness_150(self):
        # With brightness=150 the rendered bands follow the gamma
        # LUT applied to the linear palette values: the mid-grey
        # band lifts, full white stays white, and the mixed band
        # keeps its relative weights through the same curve.
        width, _height, pixels = self.boot_palette_ppm(
            'pc9821,brightness=150', name='pc9821-bright150')
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 25),
                         (self._brighten(119),) * 3)
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 75),
                         (255, 255, 255))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 125),
                         (self._brighten(51), self._brighten(85),
                          self._brighten(102)))

    def test_palette_readback_ignores_brightness(self):
        # The brightness adjustment is render-side only: an IPL
        # that programs palette entries 7 and 4 and reads them back
        # through the palette ports observes the stored values
        # verbatim, at the default brightness (via boot_floppy) and
        # again at brightness=150.
        self.boot_floppy('palread.raw', 1200 * 1024,
                         ipl=self.PALETTE_READBACK_IPL)
        image = self.scratch_file('palread.raw')
        proc = self.boot_proc(image, 'raw',
                              machine='pc9821,brightness=150')
        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         'palette readback changed under brightness:\n'
                         + proc.stdout)

    def test_display_mode_switch_256color(self):
        # On a PEGC-enabled machine the palette IPL renders the
        # same linear colours as without PEGC.
        width, _height, pixels = self.boot_palette_ppm(
            'pc9821,pegc=on', name='pc9821-pegc-pal')
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 25),
                         (119, 119, 119))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 75),
                         (255, 255, 255))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 125),
                         (51, 85, 102))

        # The mode-switch IPL draws those 16-colour bands first,
        # then switches to 256-colour mode and fills rows 0-49 and
        # 110-149 of the packed framebuffer with entry 100.  The
        # top band must now render through the 256-colour path at
        # the packed entry's own 8-bit value -- not the grey the
        # 16-colour phase drew there -- and rows the packed fill
        # never touched render palette entry 0 (black), not the
        # planar content.
        width, _height, pixels = self.boot_palette_ppm(
            'pc9821,pegc=on', ipl=self.MODE256_IPL,
            name='pc9821-mode256')
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 25),
                         (200, 100, 50))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 75),
                         (0, 0, 0))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 125),
                         (200, 100, 50))

        # With brightness=150 the 256-colour bands move along the
        # same display-side LUT as the 16-colour bands.
        width, _height, pixels = self.boot_palette_ppm(
            'pc9821,pegc=on,brightness=150', ipl=self.MODE256_IPL,
            name='pc9821-mode256-bright150')
        lifted = (self._brighten(200), self._brighten(100),
                  self._brighten(50))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 25),
                         lifted)
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 75),
                         (0, 0, 0))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 125),
                         lifted)

        width, _height, pixels = self.boot_palette_ppm(
            'pc9821,pegc=on,brightness=150',
            name='pc9821-pegc-pal-bright150')
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 25),
                         (self._brighten(119),) * 3)
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 75),
                         (255, 255, 255))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 125),
                         (self._brighten(51), self._brighten(85),
                          self._brighten(102)))

    def test_palette_machine_scale_pc9801(self):
        # pc9801 uses the same linear expansion as pc9821 (the
        # palette DAC range is 0-15 on both generations), so the
        # expected band colours are identical; keeping both tests
        # guards against a machine-dependent scale creeping back.
        width, _height, pixels = self.boot_palette_ppm('pc9801')
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 25),
                         (119, 119, 119))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 75),
                         (255, 255, 255))
        self.assertEqual(self._ppm_pixel(width, pixels, 320, 125),
                         (51, 85, 102))



    def make_d88_legacy(self, name):
        """Build a D88 image for the legacy-device-class test.

        256-byte sectors, 26 per track, 2 cylinders x 2 heads; the
        media byte claims 2HD (0x20) as on the reference disk, while the
        geometry comes from the sector headers.  The IPL sits at
        (0,0,1); the sector its legacy-class read returns, (1,0,1),
        starts with LEGACY98, and the decoys sit at (1,1,1) and
        (0,1,1).
        """
        sector_size = 256
        header_size = 688
        payloads = {
            (0, 0, 1): self.LEGACY_IPL,
            (1, 0, 1): b'LEGACY98',
            (1, 1, 1): b'DECOY-H1',
            (0, 1, 1): b'DECOY-T0',
        }
        offsets = []
        tracks = []
        pos = header_size
        for c in range(2):
            for h in range(2):
                track = bytearray()
                for r in range(1, 27):
                    data = bytearray(sector_size)
                    p = payloads.get((c, h, r))
                    if p:
                        data[0:len(p)] = p
                    hdr = (bytes([c, h, r, 1]) +
                           struct.pack('<H', 26) +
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
        hdr[0x1a] = 0x20
        struct.pack_into('<I', hdr, 0x1c, pos)
        for i, off in enumerate(offsets):
            struct.pack_into('<I', hdr, 0x20 + 4 * i, off)
        image = self.scratch_file(name)
        with open(image, 'wb') as f:
            f.write(hdr)
            for t in tracks:
                f.write(t)
        return image

    def test_compat_bios_legacy_floppy_classes(self):
        # A legacy loader addresses the floppy with
        # the legacy device classes: AH=0Eh (density/surface mode
        # set) under AL=5Fh, then recalibrate and read under
        # AL=00h.  A dispatcher that routes only the 10h/30h/70h/90h
        # classes to the floppy handler hands those calls to the
        # fixed-disk option ROM instead; the mode byte is never
        # recorded, the read reports not-ready, and the loader
        # retries forever.  The IPL exits 0x2b on any of these.
        # The legacy routing is the PC-9801 behaviour; PC-9821
        # dispatches the genuine NEC way instead (see the next
        # test), so this scenario is pinned to pc9801.
        image = self.make_d88_legacy('pc98-legacy.d88')
        proc = self.boot_proc(image, 'd88', machine='pc9801')
        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         'legacy floppy classes failed on pc9801:\n'
                         + proc.stdout)

    def test_compat_bios_pc9821_rejects_legacy_class00(self):
        # The same legacy IPL on PC-9821: the genuine two-stage
        # dispatcher consults the registration table first; with no
        # fixed-disk ROM claiming class 0 in this configuration,
        # the built-in stage rejects the class-00h mode-set call
        # (AH=40h, CF set) and the IPL takes its failure exit
        # instead of reaching the floppy handler.
        image = self.make_d88_legacy('pc98-legacy-9821.d88')
        proc = self.boot_proc(image, 'd88', machine='pc9821')
        self.assertEqual(proc.returncode, (0x2b << 1) | 1,
                         'legacy class 00h not rejected on pc9821:\n'
                         + proc.stdout)

    def test_compat_bios_ide_boot_pc9801(self):
        # Fixed-disk boot on PC-9801: the IDE ROM claims class 0
        # at POST and the IPL1-signed sector boots.
        image = self.make_ide_image('pc98-ide-9801.raw')
        proc = self.boot_ide_proc(image, 'pc9801')
        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         'IDE boot failed on pc9801:\n' + proc.stdout)

    def test_compat_bios_ide_boot_pc9821(self):
        # Fixed-disk boot on PC-9821, where INT 1Bh dispatch is
        # the genuine two-stage scheme: the boot chain's class-00h
        # calls reach the IDE ROM through its registration-table
        # claim, so the IPL1-signed sector boots the same way.
        image = self.make_ide_image('pc98-ide-9821.raw')
        proc = self.boot_ide_proc(image, 'pc9821')
        self.assertEqual(proc.returncode, self.DEBUG_EXIT_STATUS,
                         'IDE boot failed on pc9821:\n' + proc.stdout)

    def test_compat_bios_basic_boot_handover(self):
        # A disk IPL that loads a resident program and far-jumps to
        # E800:0002 expects the BASIC cold start to install the
        # vectors from the program's registration table and to walk
        # the boot sequence through the program's INT C6h services
        # (002Dh, then INT B4h, then 002Eh and 0000h) in the BASIC
        # work segment.  A firmware that leaves the E800 area
        # unimplemented never reaches the program at all.
        self.boot_floppy('basicboot.raw', 1200 * 1024,
                         ipl=self.BASIC_IPL)


if __name__ == '__main__':
    QemuSystemTest.main()
