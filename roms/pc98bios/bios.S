/*
 * Minimal PC-9821 BIOS / Main BIOS banks.
 * Copyright (C) 2026 Awe Morris
 * Copyright (C) 2026 drachen6jp
 * Copyright (C) 2026 Kazuhiko Hotta
 *
 * The combined image occupies banks 5-7 (E8000h-FFFFFh).  The ITF enters
 * FD80:0002 after paging bank 7 into the top window.  This first stage
 * installs the architectural interrupt vectors, exposes the free IDE and
 * PCI option-ROM services, and launches the fixed-disk IPL.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

.code16
.text

	/* File offset corresponding to segment FD80h offset zero. */
	.equ	FD80_FILE_BASE,	0x15800
	.equ	BIOS_SEG,	0xfd80

	.equ	PIC1_CMD,	0x0000
	.equ	PIC1_DATA,	0x0002
	.equ	PIT_CHANNEL0,	0x0071
	.equ	PIT_CONTROL,	0x0077
	.equ	KBD_DATA,	0x0041
	.equ	KBD_STATUS,	0x0043
	.equ	GDC_TEXT_PARAM,	0x0060
	.equ	GDC_TEXT_CMD,	0x0062
	.equ	GDC_MODE_1,	0x0068
	.equ	GDC_MODE_2,	0x006a
	.equ	GDC_MODE_STATUS, 0x09a0
	.equ	GDC_GRAPH_PARAM, 0x00a0
	.equ	GDC_GRAPH_CMD,	0x00a2
	.equ	GDC_DISPLAY_BANK, 0x00a4
	.equ	GDC_PALETTE_0,	0x00a8
	.equ	GDC_PALETTE_1,	0x00aa
	.equ	GDC_PALETTE_2,	0x00ac
	.equ	GDC_PALETTE_3,	0x00ae
	.equ	PCI_CONF_ADDR,	0x0cf8
	.equ	PCI_CONF_DATA,	0x0cfc
	.equ	PCI_ROM_SELECT,	0x063c
	.equ	CALENDAR_CMD,	0x0020
	.equ	CALENDAR_MODE,	0x0022
	.equ	SYSPPI_PORT_B,	0x0033
	.equ	PRINTER_DATA,	0x0040
	.equ	PRINTER_STATUS,	0x0042
	.equ	PRINTER_CONTROL, 0x0046
	.equ	FDC_MSR,	0x0090
	.equ	FDC_FIFO,	0x0092
	.equ	FDC_CTRL,	0x0094
	.equ	FDC_MODE,	0x00be
	.equ	FDC_MODE144,	0x04be
	.equ	WSS_CONFIG,	0x0f40
	.equ	WSS_INDEX,	0x0f44
	.equ	WSS_DATA,	0x0f45
	.equ	DMA_RESET,	0x001b
	.equ	DMA_PAGE_1,	0x0021
	.equ	DMA_PAGE_2,	0x0023
	.equ	DMA_PAGE_3,	0x0025
	.equ	DMA_PAGE_0,	0x0027
	.equ	DMA_BANK,	0x0029
	.equ	DMA_ACCESS,	0x0439
	.equ	DMA_PAGEH_0,	0x0e05
	.equ	BIOS_SHUTDOWN_PORT, 0x8900
	.equ	ROM_BANK_PORT,	0x043f
	.equ	ROM_BANKFLIP_PORT, 0x043d
	.equ	BASIC_BANK_SELECT, 0xe4
	.equ	BASIC_THUNK,	0x0800
	.equ	SCSI_ROM_SEG,	0xd200
	.equ	SASI_ROM_SEG,	0xd000

	.equ	KB_BUF,		0x0502
	.equ	KB_BUF_END,	0x0522
	.equ	KB_HEAD,	0x0524
	.equ	KB_TAIL,	0x0526
	.equ	KB_COUNT,	0x0528
	.equ	KB_KEY_STATE,	0x052a
	.equ	KB_SHIFT,	0x053a
	.equ	CRT_RASTER,	0x053b
	.equ	CRT_MODE,	0x053c
	.equ	CRT_CURSOR,	0x053d
	.equ	CRT_GRAPH_MODE,	0x054c
	.equ	BOOT_DEVICE,	0x0584
	.equ	TIMER_COUNT,	0x058a
	.equ	BEEP_COUNT,	0x058c
	.equ	TIMER_ACTIVE,	0x058e
	.equ	POST_BOOT_POLICY, 0x05cf	/* 0 auto, 1 floppy, 2 IDE */
	/*
	 * Private high-resolution event-timer work area.  Four simultaneous
	 * requests are sufficient for the firmware consumers exercised here;
	 * each ten-byte slot holds PB offset/segment, current/reload counts,
	 * and the one-shot/repeated mode.  This lies in the BIOS-owned reserved
	 * portion of the 0400h..05ffh system common area.
	 */
	.equ	TIMER_EVENT_DUE,	0x05d0
	.equ	TIMER_EVENT_ACTIVE,	0x05d1
	.equ	TIMER_EVENT_SLOTS,	0x05d2
	.equ	TIMER_EVENT_SLOT_SIZE,	10
	.equ	TIMER_EVENT_SLOT_COUNT,	4
	.equ	SYSTEM_FLAGS,	0x0500
	/*
	 * State carried across an INT 1Bh transfer.  Some loaders keep
	 * their stack inside the destination buffer, so the disk code cannot
	 * rely on BP-relative frame slots during the data phase.
	 */
	.equ	FDD_POS,	0x05f6	/* per-unit current cylinder (4 bytes) */
	.equ	FDD_MODE_2HD,	0x0493	/* NEC 1-MiB-class mode byte (AH=0Eh) */
	.equ	FDD_MODE_2DD,	0x05ca	/* NEC 640-KiB-class mode byte (AH=0Eh) */
	.equ	FDD_XFER_UNIT,	0x05fa
	.equ	FDD_XFER_SEEK,	0x05fb
	.equ	FDD_XFER_MOVED,	0x05fc
	.equ	FDD_XFER_ERR,	0x05fd
	.equ	FDD_XFER_NR,	0x05fe
	.equ	FDD_FRAME_SAVE,	0x9f00

	.macro	set_vector number, handler
	movw	$(\handler - FD80_FILE_BASE), (4 * \number)
	movw	$BIOS_SEG, (4 * \number + 2)
	.endm


	/*
	 * ROM BASIC area entry points at linear E8000h.
	 *
	 * The BASIC bank (bank 2) is visible only through the F8000h
	 * window, while this main-BIOS image is permanently mapped at
	 * E8000h, so a guest that far-jumps to the architectural BASIC
	 * entries lands here first.  Each entry pages bank 2 in,
	 * verifies the compatibility stub's signature, and enters the
	 * matching stub entry (boot service 0000h, disk IPL 0003h,
	 * INT 1Eh service 0006h).  Without the stub signature the
	 * machine restores the BIOS bank and halts rather than
	 * executing whatever else might occupy the bank.
	 */
	.org	0
e800_basic_service:
	.byte	0xeb, (e800_basic_svc - e800_basic_service - 2)
e800_basic_direct:
	.byte	0xeb, (e800_basic_dir - e800_basic_direct - 2)
	.org	0x000a
e800_basic_syscall:
	.byte	0xeb, (e800_basic_sys - e800_basic_syscall - 2)

e800_basic_svc:
	movw	$0x0000, %si
	jmp	e800_basic_enter
e800_basic_dir:
	movw	$0x0003, %si
	jmp	e800_basic_enter
e800_basic_sys:
	movw	$0x0006, %si
e800_basic_enter:
	cli
	movw	$ROM_BANK_PORT, %dx
	movb	$BASIC_BANK_SELECT, %al
	outb	%al, %dx
	movw	$0xf800, %ax
	movw	%ax, %ds
	cmpw	$0x4350, 0x0040
	jne	1f
	cmpw	$0x3839, 0x0042
	jne	1f
	cmpw	$0x4142, 0x0044
	jne	1f
	cmpw	$0x3153, 0x0046
	jne	1f
	pushw	$0xf800
	pushw	%si
	lret
1:
	movw	$ROM_BANKFLIP_PORT, %dx
	movb	$0x02, %al
	outb	%al, %dx
2:
	hlt
	jmp	2b

	/*
	 * QEMU fills this otherwise-unused area with an Intel MPS 1.4 floating
	 * pointer and configuration table when pc9821 SMP is selected.
	 * Firmware code does not participate in AP startup; the operating
	 * system uses the advertised local APICs and sends INIT/SIPI itself.
	 */
	.org	0x0cc40
mps_table_reserve:
	.fill	0x200, 1, 0xff

	/*
	 * Plug and Play BIOS 1.0A installation-check structure.
	 *
	 * NEC's Xa7 firmware publishes this at physical F51B0h.  Windows uses
	 * the bi-modal entry point while constructing its legacy system-device
	 * tree, so merely providing the INT 1Fh APM calls is not sufficient.
	 * Keep the entry in the permanently mapped FD80 bank instead of the
	 * pageable D800 option-ROM window used by the original firmware.
	 *
	 * The byte checksum over all 21h bytes is 05h for the fixed 1800h
	 * entry offset and FD800h protected-mode code base below.
	 */
	.org	0x0d1b0
pnp_installation_check:
	.ascii	"$PnP"
	.byte	0x10			/* specification version 1.0 */
	.byte	0x21			/* structure length */
	.word	0x0000			/* no event notification */
	.byte	0x05			/* eight-bit structure checksum */
	.long	0x00000000		/* no event-notification flag */
	.word	0x1800			/* real-mode entry offset */
	.word	BIOS_SEG		/* real-mode entry segment */
	.word	0x1800			/* protected-mode entry offset */
	.long	0x000fd800		/* protected-mode code-segment base */
	.ascii	"PC98"			/* OEM device identifier */
	.word	0x0000			/* real-mode BIOS data segment */
	.long	0x00000000		/* protected-mode BIOS data base */

	/*
	 * PC-9821 machine-capability table at physical F8E80h.
	 *
	 * Later NEC operating systems use this fixed table in addition to the
	 * ordinary BIOS work area when selecting their machine-specific IOS
	 * path.  NP21/W documents the relevant fields: byte 04h advertises
	 * PCI and other platform facilities, byte 10h is the IDE-device bitmap,
	 * byte 11h carries serial/CD-ROM capability flags, and byte 3fh is the
	 * PC-9821 model number.  The common 98h,21h header identifies the table
	 * as a PC-9821 descriptor.
	 *
	 * The values describe the Xa7-compatible machine implemented by
	 * -M pc9821.  Byte 10h is zero in ROM and is exposed through the
	 * hardware's writable F8E90h latch, which the ITF seeds from the actual
	 * IDE attachment bitmap.
	 */
	.org	0x10e80
	.byte	0x98, 0x21, 0x1f, 0x20
	.byte	0x2c, 0xb0, 0x00, 0x00
	.fill	8, 1, 0x00
	.byte	0x00, 0xb8
	.fill	45, 1, 0x00
	.byte	0x21

	.org	FD80_FILE_BASE
	.globl	_start
_start:
	jmp	cold_start
	jmp	cold_start		/* ITF post-initialisation entry, +0002h */

cold_start:
	cli
	cld
	/*
	 * Keep the temporary POST stack above the IVT and the BIOS work area.
	 * SS:SP=0060:0100 gives us physical 0700h growing down; the IPL installs
	 * its own stack before it needs this part of memory.
	 */
	movw	$0x0060, %ax
	movw	%ax, %ss
	movw	$0x0100, %sp
	xorw	%ax, %ax
	movw	%ax, %ds
	movw	%ax, %es
	movw	%ax, %fs
	movw	%ax, %gs
	movb	%al, POST_BOOT_POLICY
	movw	$FDD_POS, %di
	movw	$4, %cx
	rep	stosb
	movw	$TIMER_EVENT_DUE, %di
	movw	$(2 + TIMER_EVENT_SLOT_SIZE * TIMER_EVENT_SLOT_COUNT), %cx
	rep	stosb

	/*
	 * Undo the temporary flat-segment and A20 state used by the free ITF's
	 * extended-memory probe.  The NEC Xa7 BIOS enters the IPL with A20
	 * masked, ordinary 64-KiB real-mode segment limits and CR0=00000032h.
	 * DOS uses the 1-MiB wraparound while detecting the processor and its
	 * initial memory layout, so leaking the probe state breaks kernel
	 * initialisation even though all disk reads themselves are correct.
	 */
	movl	$0x00000032, %eax
	movl	%eax, %cr0
	movb	$0x03, %al
	outb	%al, $0xf6

	call	install_vectors
	/*
	 * Match the uPD4993A mode left by the NEC PC-9821 POST.  Windows NT's
	 * HAL accesses the calendar hardware directly after boot and assumes
	 * this extended format.  INT 1Ch discards its four-bit prefix below so
	 * callers still receive the documented six-byte BIOS representation.
	 */
	movb	$0xef, %al
	outb	%al, $CALENDAR_MODE
	/*
	 * The ITF's destructive memory probe leaves unowned low-memory bytes
	 * filled with FFh.  The main BIOS must initialise the IDE in-progress
	 * counter before the option ROM starts using INC/DEC around INT 1Bh.
	 * Starting at FFh would make every completed request appear busy.
	 */
	movb	$0x00, 0x0456
	/*
	 * Preserve the free ITF's memory-size and CPU-capability results at
	 * 0401h/0481h.  The free ITF disables the unused PC-9821 16-MiB
	 * system window, so 0401h=78h describes all 15 MiB of extended RAM
	 * below 16 MiB.  Keep the port-43Bh state and this report in agreement.
	 */
	movw	$0x0480, 0x0486
	/*
	 * BIOS_FLAG3 bit 6 advertises the extended PC-9821 keyboard command
	 * set; bit 1 is the companion Xa-class system capability flag.  Keep
	 * both bits for the NT keyboard/platform classification used during
	 * setup.  A separate Windows 2000 boot test with only bit 1 cleared
	 * remained stuck at the same point.
	 */
	orb	$0x42, 0x0481
	movb	$0x96, 0x0485		/* FDC interrupt-completion countdown */
	movb	$0x84, 0x053c
	/*
	 * Size of the writable native graphics raster in the BIOS work area.
	 * Xa-class firmware publishes 1900h (640 x 400 at 16 pixels per word).
	 * NEC's NT display hand-off uses this value when erasing the GDC boot
	 * surface; zero leaves the final "Windows is starting" frame visible
	 * even though the kernel and Core-Graph driver have already started.
	 */
	movw	$0x1900, 0x054a
	movw	$0x704f, 0x054c
	call	pegc_probe
	/*
	 * BIOS_FLAG0 bit 1 advertises the 1-MiB floppy interface (the native
	 * PC-98 1.2-MiB format).  The controller exists even when no medium is
	 * inserted.  NEC Xa7 firmware therefore publishes 03h here; leaving
	 * the bit clear makes NTDETECT classify the FDC inconsistently with
	 * the hardware it subsequently probes.
	 */
	orb	$0x02, SYSTEM_FLAGS
	/*
	 * Publish the floppy unit map at 055Ch from the drives that actually
	 * answer the controller.  A constant one-drive map makes guests treat
	 * a second attached drive as absent and never access it at all.
	 */
	call	fdd_probe_units
	movb	$0xff, 0x0493
	movw	$0x0258, 0x0598
	movb	$0xfe, 0x05a4		/* no pending FDC recalibrate result */
	movb	$0x77, 0x05ae
	movb	$0xff, 0x05ca
	movb	$0x96, 0x05cb
	/*
	 * Xa7 drive-class summary observed after the IDE option ROM probe.
	 * The precise drive map remains in 0457h/05BAh/F8E90h.
	 */
	movb	$0x07, 0x05b0
	/*
	 * Xa7 POST clears the expansion-equipment summary after probing the
	 * integrated devices.  Keep the hand-off value observed by NTDETECT;
	 * legacy PC-9801-86 software probes the sound board directly through
	 * 0A460h/0188h.
	 */
	movb	$0x00, 0x05b3
	/*
	 * Mask the three 8251 interrupt sources (port C bits 0-2: RXRDY,
	 * TXEMPTY, TXRDY).  The system PPI's port C comes out of reset with
	 * every bit set, which leaves IRQ 4 asserted by the idle transmitter.
	 * The 8259 is edge-triggered, so a driver that only enables RXRDY
	 * (ELKS rs_open() does a read-modify-write of port C) would then never
	 * see an edge for received characters.
	 */
	movb	$0x00, %al		/* port C bit 0 reset: RXRDY */
	outb	%al, $0x37
	movb	$0x02, %al		/* port C bit 1 reset: TXEMPTY */
	outb	%al, $0x37
	movb	$0x04, %al		/* port C bit 2 reset: TXRDY */
	outb	%al, $0x37
	call	keyboard_init
	call	crt_init
	call	dma_init
	call	wss_init

#if 1
//PCI initial code
	movw	$PCI_ROM_SELECT, %dx
	movb	$0x01, %al
	outb	%al, %dx
	/*
	 * The port write above gates the C-Bus option ROMs in on the
	 * PCI machines.  Run the SASI board's install entry before the
	 * IDE ROM install entry, so the SASI ROM claims the fixed-disk
	 * classes 0 and 8 first when a SASI disk is attached.  The
	 * board's initialisation is deferred until after the IDE
	 * initialisation below (see sasi_rom_init).  Without the board
	 * the signature check fails and POST is unaffected.
	 */
	call	sasi_rom_install
	lcall	$0xd800, $0x000c
#endif
	/*
	 * Select, register, and initialise the internal IDE option ROM.  Its
	 * install entry publishes the owning ROM segment in 04B0h/04B8h and
	 * fills the four-byte disk dispatch template at 04D8h.  DOS and IOS use
	 * those work-area cells when classifying the fixed-disk BIOS.
	 */
	call	select_ide_rom
	call	scsi_rom_init
	movw	$0x04d8, %bx
	lcall	$0xd800, $0x000c
	lcall	$0xd800, $0x000f

	/*
	 * Initialise the SASI board only now: the IDE initialisation
	 * above rewrites the low nibble of the drive bitmap at 055Dh
	 * wholesale, so the units the SASI INITIALIZE publishes would
	 * not survive it.  Its install entry already ran at the
	 * gate-in point, ahead of the IDE install, to claim the
	 * fixed-disk classes.
	 */
	call	sasi_rom_init

	/*
	 * Keyboard and the slave cascade.  Keep IRQ0 masked here, matching the
	 * Xa7 firmware; clients that use the BIOS one-shot timer explicitly
	 * load TIMER_COUNT and unmask it.
	 */
	movb	$0x7d, %al
	outb	%al, $PIC1_DATA
	sti

	/*
	 * Give the free firmware a visible POST hand-off like the original
	 * PC-9821 firmware.  The ITF has already sized memory; do not touch the
	 * contents again here, merely report the installed amount and hold the
	 * message for one second.  INT 1Ch/AH=06h supplies both the short
	 * power-on tone and an interrupt-driven delay, so this does not depend
	 * on the host CPU's execution speed.
	 */
	call	post_memory_message
	call	post_diagnostics_message
	movw	$10, %cx		/* 100-ms power-on tone */
	movw	$880, %dx
	movb	$0x06, %ah
	int	$0x1c
	pushw	%cs
	popw	%es
	movw	$(post_delay_done - FD80_FILE_BASE), %bx
	movw	$100, %cx		/* 100 x 10 ms = one second */
	movb	$0x02, %ah
	int	$0x1c
1:
	cmpb	$0, TIMER_ACTIVE
	je	2f
	hlt
	jmp	1b
2:
	call	post_setup_check

	/*
	 * Prefer an inserted floppy, as the original firmware does.  fdd_boot
	 * distinguishes the native 1.2-MiB (1024-byte sectors) format from the
	 * later 1.44-MiB format using the N byte returned by the uPD765A.
	 */
boot_retry:
	cmpb	$2, POST_BOOT_POLICY
	je	1f
	call	fdd_boot
	cmpb	$1, POST_BOOT_POLICY
	je	boot_failed

	/* The IDE ROM reads two IPL sectors and far-calls 1FC0:0000. */
1:
	lcall	$0xd800, $0x0015
	cmpb	$0, POST_BOOT_POLICY
	jne	boot_failed
	/*
	 * Try the SASI board's drives before the SCSI board: its boot
	 * entry returns at once for a unit INITIALIZE did not publish.
	 */
	call	sasi_rom_present
	jnc	sasi_boot_done
	movb	$0x0a, %al
	lcall	$SASI_ROM_SEG, $0x0015
	movb	$0x0b, %al
	lcall	$SASI_ROM_SEG, $0x0015
sasi_boot_done:
	call	scsi_rom_present
	jnc	boot_failed
	movb	$0x0c, %al		/* recognised SCSI fixed-disk class */
	lcall	$SCSI_ROM_SEG, $0x0015

boot_failed:
	jmp	basic_boot

basic_missing:
	call	post_boot_error
	movb	$0x00, %ah
	int	$0x18
	jmp	boot_retry

/*
 * Enter the optional free ROM BASIC compatibility stub in bank 2.
 *
 * Switching the F8000h window while executing the main BIOS from that same
 * window would replace the instruction stream immediately.  Copy a short
 * bank-switching thunk to ordinary RAM, execute the switch there, verify the
 * pc98basic.bin signature and only then enter F800:0000.  An unrelated
 * pc98bank2.bin is left untouched and falls back to the existing retry UI.
 */
basic_boot:
	cli
	cld
	pushw	%cs
	popw	%ds
	xorw	%ax, %ax
	movw	%ax, %es
	movw	$(basic_bank_thunk - FD80_FILE_BASE), %si
	movw	$BASIC_THUNK, %di
	movw	$(basic_bank_thunk_end - basic_bank_thunk), %cx
	rep	movsb
	ljmp	$0x0000, $BASIC_THUNK

basic_bank_thunk:
	movw	$ROM_BANK_PORT, %dx
	movb	$BASIC_BANK_SELECT, %al
	outb	%al, %dx
	movw	$0xf800, %ax
	movw	%ax, %ds
	cmpw	$0x4350, 0x0040
	jne	1f
	cmpw	$0x3839, 0x0042
	jne	1f
	cmpw	$0x4142, 0x0044
	jne	1f
	cmpw	$0x3153, 0x0046
	jne	1f
	ljmp	$0xf800, $0x0000
1:
	movw	$ROM_BANKFLIP_PORT, %dx
	movb	$0x02, %al
	outb	%al, %dx
	ljmp	$BIOS_SEG, $(basic_missing - FD80_FILE_BASE)
basic_bank_thunk_end:

/*
 * Select the internal IDE option ROM in the D8000 window.
 *
 * PCI PC-9821 maps the base option ROM with selector 0, while pre-PCI
 * PC-9801 uses selector 1.  Configuration mechanism #1 returns all ones
 * when the PCI host bridge is absent, allowing one BIOS image to choose
 * the correct value at runtime.
 */
select_ide_rom:
	pushl	%eax
	pushw	%dx
	movl	$0x80000000, %eax
	movw	$PCI_CONF_ADDR, %dx
	outl	%eax, %dx
	movw	$PCI_CONF_DATA, %dx
	inl	%dx, %eax
	cmpl	$0xffffffff, %eax
	sete	%al
	movw	$PCI_ROM_SELECT, %dx
	outb	%al, %dx
	popw	%dx
	popl	%eax
	ret

/*
 * The PC-9801-92 ROM is a conventional C-Bus option ROM at D2000h.  Its
 * header has the 55h AAh signature at offset 9 and a far-callable
 * initialisation entry at offset 0.  Initialisation installs the common
 * SCSI BIOS dispatcher used by DOS drivers; the boot entry at offset 15h is
 * invoked separately after the built-in IDE path has failed.
 */
scsi_rom_init:
	call	scsi_rom_present
	jnc	1f
	lcall	$SCSI_ROM_SEG, $0x0000
1:
	ret

scsi_rom_present:
	pushw	%ax
	pushw	%es
	movw	$SCSI_ROM_SEG, %ax
	movw	%ax, %es
	cmpw	$0xaa55, %es:0x0009
	jne	1f
	stc
	jmp	2f
1:
	clc
2:
	popw	%es
	popw	%ax
	ret

install_vectors:
	pushw	%ax
	pushw	%cx
	pushw	%di

	/*
	 * Start with the mostly-null IVT used by the Xa7 firmware.  NEC DOS
	 * classifies and chains the low exception vectors by their initial
	 * targets, so filling all 256 entries with one generic handler changes
	 * its wrapper allocation (notably INT 29h during Windows 95 startup).
	 */
	xorl	%eax, %eax
	xorw	%di, %di
	movw	$0x100, %cx
	rep stosl

	set_vector 0x00, default_int
	set_vector 0x01, default_int
	set_vector 0x02, default_nmi
	set_vector 0x03, default_int
	set_vector 0x04, default_int
	set_vector 0x05, default_int
	set_vector 0x06, default_int
	set_vector 0x07, default_int
	set_vector 0x08, timer_irq
	set_vector 0x09, keyboard_irq
	set_vector 0x0a, default_int_alt
	set_vector 0x0b, default_int_alt
	set_vector 0x0c, default_int_0c
	set_vector 0x0d, default_int_alt
	set_vector 0x0e, default_int_alt
	set_vector 0x0f, default_int_alt
	set_vector 0x10, default_int
	set_vector 0x11, default_int_11
	set_vector 0x12, default_int_alt
	set_vector 0x13, default_int_13
	set_vector 0x14, default_int_alt
	set_vector 0x15, default_int_alt
	set_vector 0x16, default_int_alt
	set_vector 0x17, default_int_17
	set_vector 0x18, int18
	set_vector 0x19, default_int_19
	set_vector 0x1a, int1a
	set_vector 0x1b, int1b
	set_vector 0x1c, int1c
	set_vector 0x1d, default_int
	set_vector 0x1e, default_int_1e
	set_vector 0x1f, int1f

	/*
	 * The early DOS bootstrap can issue INT 21h before installing its final
	 * dispatcher.  Keep 20h/21h harmless, but leave 22h and above null like
	 * the NEC firmware (INT 29h in particular must start at 0000:0000).
	 */
	set_vector 0x20, default_int
	set_vector 0x21, default_int

	popw	%di
	popw	%cx
	popw	%ax
	ret

keyboard_init:
	pushw	%ax
	pushw	%cx
	pushw	%di
	xorw	%ax, %ax
	movw	$KB_BUF, %di
	/* 502h..521h is the 16-entry key ring; 522h is a table pointer. */
	movw	$0x0020, %cx
	rep	stosb
	/* 528h count/retry, 52Ah..539h key-state groups, 53Ah shift. */
	movw	$KB_COUNT, %di
	movw	$0x0013, %cx
	rep	stosb
	movw	$KB_BUF, KB_HEAD
	movw	$KB_BUF, KB_TAIL
	movb	$0x3a, %al
	outb	%al, $KBD_STATUS
	movb	$0x32, %al
	outb	%al, $KBD_STATUS
	movb	$0x16, %al
	outb	%al, $KBD_STATUS
	popw	%di
	popw	%cx
	popw	%ax
	ret

crt_init:
	pushw	%ax
	/*
	 * Standard PC-98 packed digital palette: colours 0..7 map to black,
	 * blue, red, magenta, green, cyan, yellow, and white.  The display
	 * device resets these registers to zero, so omitting this makes all
	 * four GDC planes render as black even after AH=40h starts graphics.
	 */
	/*
	 * Each register describes two of the eight colours.  A8h owns white
	 * and magenta, while AEh owns green and black; the previous values for
	 * those two registers were reversed and consequently mapped colour 0
	 * (the normal text background) to magenta.
	 */
	movb	$0x37, %al
	outb	%al, $GDC_PALETTE_0
	movb	$0x15, %al
	outb	%al, $GDC_PALETTE_1
	movb	$0x26, %al
	outb	%al, $GDC_PALETTE_2
	movb	$0x04, %al
	outb	%al, $GDC_PALETTE_3
	movb	$0x0f, CRT_RASTER	/* 400-line, 25-row text */
	movb	$0x84, CRT_MODE
	call	dipsw_crt_mode
	movb	$0x00, CRT_CURSOR	/* blinking cursor */
	call	gdc_cursor_form		/* initially hidden until AH=11h */
	/*
	 * IPLs inherit a running text display from POST.  NEC DOS starts the
	 * text GDC itself, which had hidden this omission, while GRUB/98 only
	 * selects the CRT mode and clears VRAM before drawing its menu.
	 */
	movb	$0x0d, %al		/* START */
	outb	%al, $GDC_TEXT_CMD
	/* Reserve the 25th row for the FEP status line from the start. */
	call	text_areas_init
	popw	%ax
	ret

/*
 * Draw the NEC-style "MEMORY 640KB + nKB OK" at the upper left.
 * PC-98 text VRAM stores a 16-bit character cell at A000:row*160 and an
 * attribute byte for that cell 2000h bytes later.  WA_EXTMEM (0594h) is the
 * number of whole megabytes above the reserved 16-MiB boundary.  The second
 * number is memory above the conventional first MiB, so a 64-MiB machine
 * reports 63 * 1024 = 64512 KiB.
 */
post_memory_message:
	pushw	%ax
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%di
	pushw	%es

	movw	$0xa000, %ax
	movw	%ax, %es
	xorw	%di, %di
	movw	$(post_memory_prefix - FD80_FILE_BASE), %si
	call	post_puts

	movzwl	0x0594, %eax
	addl	$15, %eax
	shll	$10, %eax
	xorw	%cx, %cx
	movl	$10, %ebx
1:
	xorl	%edx, %edx
	divl	%ebx
	pushw	%dx
	incw	%cx
	testl	%eax, %eax
	jnz	1b
2:
	popw	%ax
	addb	$'0', %al
	call	post_putc
	loop	2b

	movw	$(post_memory_suffix - FD80_FILE_BASE), %si
	call	post_puts
	popw	%es
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
	ret

post_diagnostics_message:
	pushw	%ax
	pushw	%si
	pushw	%di
	pushw	%es
	movw	$0xa000, %ax
	movw	%ax, %es
	movw	$160, %di
	movw	$(post_diagnostics_text - FD80_FILE_BASE), %si
	call	post_puts
	popw	%es
	popw	%di
	popw	%si
	popw	%ax
	ret

/*
 * TAB during the one-second POST banner opens a small, non-persistent boot
 * setup.  QEMU device properties remain the persistent source of hardware
 * configuration; this selector only chooses auto, floppy-only, or IDE-only
 * boot for the current reset.
 */
post_setup_check:
	pushw	%ax
	pushw	%bx
	pushw	%si
	pushw	%di
	pushw	%es
	cmpb	$0, KB_COUNT
	je	9f
	movw	KB_HEAD, %si
	cmpb	$0x0f, 1(%si)		/* TAB scan code */
	jne	9f
	call	key_dequeue
	call	post_clear_screen
	movw	$0xa000, %ax
	movw	%ax, %es
	xorw	%di, %di
	movw	$(post_setup_title - FD80_FILE_BASE), %si
	call	post_puts
	movw	$320, %di
	movw	$(post_setup_diag - FD80_FILE_BASE), %si
	call	post_puts
	movw	$640, %di
	movw	$(post_setup_auto - FD80_FILE_BASE), %si
	call	post_puts
	movw	$800, %di
	movw	$(post_setup_floppy - FD80_FILE_BASE), %si
	call	post_puts
	movw	$960, %di
	movw	$(post_setup_ide - FD80_FILE_BASE), %si
	call	post_puts
1:
	sti
	cmpb	$0, KB_COUNT
	jne	2f
	hlt
	jmp	1b
2:
	call	key_dequeue
	cmpb	$'1', %al
	je	3f
	cmpb	$'2', %al
	je	4f
	cmpb	$'3', %al
	jne	1b
	movb	$2, POST_BOOT_POLICY
	jmp	5f
3:
	movb	$0, POST_BOOT_POLICY
	jmp	5f
4:
	movb	$1, POST_BOOT_POLICY
5:
	call	post_clear_screen
9:
	popw	%es
	popw	%di
	popw	%si
	popw	%bx
	popw	%ax
	ret

post_boot_error:
	pushw	%ax
	pushw	%si
	pushw	%di
	pushw	%es
	call	post_clear_screen
	movw	$0xa000, %ax
	movw	%ax, %es
	movw	$160, %di
	movw	$(post_boot_error_text - FD80_FILE_BASE), %si
	call	post_puts
	movw	$480, %di
	movw	$(post_boot_retry_text - FD80_FILE_BASE), %si
	call	post_puts
	popw	%es
	popw	%di
	popw	%si
	popw	%ax
	ret

post_clear_screen:
	pushw	%ax
	pushw	%cx
	pushw	%di
	pushw	%es
	movw	$0xa000, %ax
	movw	%ax, %es
	xorw	%di, %di
	movw	$2000, %cx
1:
	movw	$0x0020, %es:(%di)
	movb	$0xe1, %es:0x2000(%di)
	addw	$2, %di
	loop	1b
	popw	%es
	popw	%di
	popw	%cx
	popw	%ax
	ret

post_puts:
	movb	%cs:(%si), %al
	incw	%si
	testb	%al, %al
	jz	1f
	call	post_putc
	jmp	post_puts
1:
	ret

post_putc:
	xorb	%ah, %ah
	movw	%ax, %es:(%di)
	movb	$0xe1, %es:0x2000(%di)
	addw	$2, %di
	ret

post_memory_prefix:
	.asciz	"MEMORY 640KB + "
post_memory_suffix:
	.asciz	"KB OK"
post_diagnostics_text:
	.asciz	"BIOS DIAGNOSTICS OK   TAB: SETUP"
post_setup_title:
	.asciz	"PC-98 COMPATIBILITY BIOS SETUP"
post_setup_diag:
	.asciz	"MEMORY / FDC / IDE BIOS: READY"
post_setup_auto:
	.asciz	"1  AUTO BOOT"
post_setup_floppy:
	.asciz	"2  FLOPPY BOOT ONLY"
post_setup_ide:
	.asciz	"3  IDE BOOT ONLY"
post_boot_error_text:
	.asciz	"BOOT ERROR: NO BOOTABLE FLOPPY OR IDE DISK"
post_boot_retry_text:
	.asciz	"INSERT MEDIA AND PRESS RETURN TO RETRY"

post_delay_done:
	iret

/*
 * Select IRQ3/DMA1 for the built-in WSS.  OPNA uses its alternate IRQ12
 * setting, so programming both fields here avoids leaving the two sound
 * devices on IRQ12 until a guest driver reconfigures the WSS.  The latch
 * remains writable, so Windows can still assign PnP resources.
 *
 * Initialising only that latch is insufficient.  The NEC POST also puts
 * the CS4231 into mode 2, disables playback/capture, and establishes its
 * mixer/format defaults.  Suika3 probes those indirect registers before
 * choosing its fallback DMA channel; against the bare device-reset state it
 * repeatedly writes the playback format without PMCE and stops in sound
 * initialisation before reaching the display driver.
 */
wss_init:
	pushw	%ax
	pushw	%cx
	pushw	%dx
	pushw	%si
	movw	$WSS_CONFIG, %dx
	movb	$0x0a, %al
	outb	%al, %dx

	/* Wait for codec initialisation-in-progress to clear. */
	movw	$WSS_INDEX, %dx
	movw	$0xffff, %cx
1:
	inb	%dx, %al
	testb	$0x80, %al
	jz	2f
	outb	%al, $0x5f
	loop	1b

2:
	movw	$(wss_init_table - FD80_FILE_BASE), %si
	movw	$((wss_init_table_end - wss_init_table) / 2), %cx
3:
	movw	$WSS_INDEX, %dx
	movb	%cs:(%si), %al
	outb	%al, %dx
	incw	%si
	movw	$WSS_DATA, %dx
	movb	%cs:(%si), %al
	outb	%al, %dx
	incw	%si
	loop	3b

	popw	%si
	popw	%dx
	popw	%cx
	popw	%ax
	ret

wss_init_table:
	.byte	0x0c, 0xc0
	.byte	0x1a, 0xc0
	.byte	0x00, 0x00
	.byte	0x01, 0x00
	.byte	0x0d, 0x00
	.byte	0x10, 0x80
	.byte	0x49, 0x0c
	.byte	0x04, 0x88
	.byte	0x05, 0x88
	.byte	0x12, 0x08
	.byte	0x13, 0x08
	.byte	0x02, 0x04
	.byte	0x03, 0x04
	.byte	0x06, 0x00
	.byte	0x07, 0x00
wss_init_table_end:

/*
 * Initialise the uPD71037-compatible DMA controller before handing control
 * to DOS.  In particular, 0439h=0B4h enables the PC-9821 low-memory access
 * mode used by legacy DMA clients.  Leaving the device-reset value zero
 * lets a WSS driver program channel 1 but prevents the transfer from ever
 * advancing, so the application waits forever for its first interrupt.
 */
dma_init:
	pushw	%ax
	pushw	%cx
	pushw	%dx

	movw	$DMA_ACCESS, %dx
	movb	$0xb4, %al
	outb	%al, %dx

	movw	$DMA_RESET, %dx
	xorb	%al, %al
	outb	%al, %dx

	movw	$DMA_PAGE_0, %dx
	outb	%al, %dx
	movw	$DMA_PAGE_1, %dx
	outb	%al, %dx
	movw	$DMA_PAGE_2, %dx
	outb	%al, %dx
	movw	$DMA_PAGE_3, %dx
	outb	%al, %dx

	movw	$DMA_PAGEH_0, %dx
	movw	$4, %cx
1:
	outb	%al, %dx
	addw	$2, %dx
	loop	1b

	movw	$DMA_BANK, %dx
	xorb	%al, %al
	movw	$4, %cx
2:
	outb	%al, %dx
	incb	%al
	loop	2b

	popw	%dx
	popw	%cx
	popw	%ax
	ret

default_int:
	iret
default_int_alt:
	iret
default_nmi:
	iret
default_int_0c:
	iret
default_int_11:
	iret
default_int_13:
	iret
default_int_17:
	iret
default_int_19:
	iret
default_int_1e:
	iret
timer_irq:
	/*
	 * Preserve the Xa7 low-resolution handler's interrupt window exactly.
	 * In particular, the handler enables interrupts before touching the
	 * countdown word and disables them only while acknowledging the PIC.
	 * Windows 95 uses this one-shot while calibrating IOS timing.
	 */
	sti
	pushw	%ax
	pushw	%ds
	xorw	%ax, %ax
	movw	%ax, %ds

	cmpw	$0, BEEP_COUNT
	je	1f
	decw	BEEP_COUNT
	jne	1f
	movb	$0x07, %al		/* system-PPI port C bit 3 set: off */
	outb	%al, $0x37
1:
	call	timer_events_tick
	cmpb	$0, TIMER_ACTIVE
	je	timer_no_single
	decw	TIMER_COUNT
	je	timer_expired
timer_no_single:
	cmpb	$0, TIMER_ACTIVE
	jne	timer_continue
	cmpw	$0, BEEP_COUNT
	jne	timer_continue
	cmpb	$0, TIMER_EVENT_ACTIVE
	jne	timer_continue

	/*
	 * No BIOS-owned timer source remains.  Do not mask IRQ0 here: DOS
	 * applications commonly replace vector 08h, program PIT channel 0 as
	 * a periodic clock, and chain to the old BIOS handler.  Masking the
	 * line from the chained handler lets exactly one application tick
	 * through and then freezes all time-based rendering (Suika3's message
	 * window was the visible symptom).  Explicit BIOS one-shots still mask
	 * the line in timer_expired before invoking their callback.
	 */
	cli
	movb	$0x20, %al
	outb	%al, $PIC1_CMD
	outb	%al, $0x5f
	sti
	call	timer_events_dispatch
	popw	%ds
	popw	%ax
	iret

timer_continue:
	cli
	movb	$0x20, %al
	outb	%al, $PIC1_CMD
	outb	%al, $0x5f
	call	timer_program_10ms
	sti
	call	timer_events_dispatch
	popw	%ds
	popw	%ax
	iret

timer_expired:
	/*
	 * The low-resolution single-event service installs its callback as
	 * INT 07h.  Mask the completed one-shot before invoking it, exactly as
	 * the NEC FD80 BIOS does.  Leave the interrupted general registers
	 * live: DOS's Windows loader deliberately returns DX=1 from this
	 * callback to terminate its keyboard-sense wait loop.
	 */
	movb	$0, TIMER_ACTIVE
	cmpw	$0, BEEP_COUNT
	jne	1f
	cmpb	$0, TIMER_EVENT_ACTIVE
	jne	1f
	inb	$PIC1_DATA, %al
	orb	$0x01, %al
	outb	%al, $0x5f
	outb	%al, $PIC1_DATA
1:
	movb	$0x20, %al
	outb	%al, $PIC1_CMD
	outb	%al, $0x5f
	sti
	call	timer_events_dispatch
	popw	%ds
	popw	%ax
	int	$0x07
	iret

/*
 * Continue the 10-ms interval by loading channel 0 with 24576
 * (2.4576 MHz / 100), and unmask IRQ0.  This is an internal helper:
 * public AH=03h is the high-resolution event-cancel service.
 */
timer_program_10ms:
	pushw	%ax
	xorb	%al, %al		/* 24576 = 6000h */
	outb	%al, $PIT_CHANNEL0
	movb	$0x60, %al
	outb	%al, $PIT_CHANNEL0
	inb	$PIC1_DATA, %al
	andb	$0xfe, %al
	outb	%al, $0x5f
	outb	%al, $PIC1_DATA
	popw	%ax
	ret

/*
 * Advance the four high-resolution event slots by one 10-ms tick.  The
 * callbacks are deferred until after the PIC has been acknowledged so a
 * slow guest handler cannot hold IRQ0 asserted.
 */
timer_events_tick:
	pushw	%ax
	pushw	%bx
	pushw	%cx
	pushw	%si
	movw	$TIMER_EVENT_SLOTS, %si
	movw	$TIMER_EVENT_SLOT_COUNT, %cx
	movb	$1, %bl
1:
	cmpb	$0, 8(%si)
	je	3f
	cmpw	$0, 4(%si)
	je	3f
	decw	4(%si)
	jne	3f
	orb	%bl, TIMER_EVENT_DUE
	cmpb	$2, 8(%si)		/* repeated event */
	jne	3f
	movw	6(%si), %ax
	movw	%ax, 4(%si)
3:
	shlb	$1, %bl
	addw	$TIMER_EVENT_SLOT_SIZE, %si
	loop	1b
	popw	%si
	popw	%cx
	popw	%bx
	popw	%ax
	ret

/*
 * Deliver due callbacks with an interrupt-compatible stack frame.  Event
 * handlers return with IRET and use AH=ffh to retain a repeated event or
 * AH=00h to stop it.  A one-shot slot is released before entry so the
 * callback may immediately reuse its parameter block.
 */
timer_events_dispatch:
	pushw	%ax
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%di
	pushw	%es
	movb	TIMER_EVENT_DUE, %dl
	testb	%dl, %dl
	jz	5f
	movw	$TIMER_EVENT_SLOTS, %si
	movw	$TIMER_EVENT_SLOT_COUNT, %cx
	movb	$1, %dh
1:
	testb	%dh, %dl
	jz	4f
	movb	%dh, %al
	notb	%al
	andb	%al, TIMER_EVENT_DUE
	movzbw	8(%si), %di
	testw	%di, %di
	jz	4f
	movw	(%si), %bx
	movw	2(%si), %ax
	movw	%ax, %es
	cmpw	$1, %di
	jne	2f
	movb	$0, 8(%si)
	decb	TIMER_EVENT_ACTIVE
2:
	pushf
	lcall	*%es:8(%bx)
	cmpw	$2, %di
	jne	4f
	cmpb	$0xff, %ah
	je	4f
	cmpb	$0, 8(%si)		/* callback may have cancelled itself */
	je	4f
	movb	$0, 8(%si)
	decb	TIMER_EVENT_ACTIVE
4:
	shlb	$1, %dh
	addw	$TIMER_EVENT_SLOT_SIZE, %si
	loop	1b
5:
	popw	%es
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
	ret

/*
 * PC-98 keyboard IRQ (master IRQ1/vector 09h).  Store the raw scan code in
 * AH and a conservative ASCII value in AL.  The complete national-layout
 * translation tables belong to the next main-BIOS increment; DOS can still
 * use scan codes and the common alphanumeric subset below.
 */
keyboard_irq:
	pushw	%ax
	pushw	%bx
	pushw	%cx
	/*
	 * The ASCII translation below needs DL for the Shift state.  DOS keeps
	 * live values in DX across IRQ1, so preserve it here; otherwise the
	 * first Shift-modified key corrupts the interrupted program and input
	 * stops.
	 */
	pushw	%dx
	pushw	%ds
	xorw	%ax, %ax
	movw	%ax, %ds
	inb	$KBD_DATA, %al

	/*
	 * Maintain the 16-byte direct key-state table used by INT 18h/AH=04h.
	 * A PC-98 break code is the make code with bit 7 set.
	 */
	movb	%al, %ch		/* raw make/break code */
	movb	%al, %bl
	andb	$0x7f, %bl
	movb	%bl, %cl
	andb	$0x07, %cl
	movb	$0x01, %ah
	shlb	%cl, %ah
	shrb	$3, %bl
	xorb	%bh, %bh
	testb	$0x80, %ch
	jnz	keyboard_break
	orb	%ah, KB_KEY_STATE(%bx)

	/*
	 * Update the shift-state byte exposed by INT 18h AH=02h.  The
	 * modifier make codes 70h (SHIFT), 71h (GRPH), 72h (KANA), 73h
	 * (CAPS) and 74h (CTRL) only set their bit; real PC-98 firmware does
	 * not also queue them as key data, so software that drains KB_BUF
	 * never sees a bare modifier.  Right-hand SHIFT is reported as 7Dh
	 * or 7Eh and sets the same bit.
	 */
	cmpb	$0x70, %ch
	je	keyboard_shift_make
	cmpb	$0x7d, %ch
	je	keyboard_shift_make
	cmpb	$0x71, %ch
	jb	keyboard_buffer_make
	cmpb	$0x75, %ch
	jae	keyboard_buffer_make
	orb	%ah, KB_SHIFT
	jmp	keyboard_done
keyboard_shift_make:
	orb	$0x01, KB_SHIFT
	jmp	keyboard_done

keyboard_buffer_make:
	cmpb	$16, KB_COUNT
	jae	keyboard_done

	movb	%ch, %ah
	xorb	%al, %al
	/*
	 * AH = scan code, DL = current Shift state.  The shared translator
	 * returns the JIS ASCII byte in AL (zero for keys without a
	 * character).
	 */
	movb	KB_SHIFT, %dl
	call	keyboard_ascii_translate
keyboard_shift_ascii_done:
	/*
	 * The direct key-state byte uses bit 4 for CTRL (scan code 74h).
	 * DOS consumes the ASCII byte from this BIOS queue, rather than
	 * reconstructing it from the raw scan code, so translate the ordinary
	 * alphabetic and @.._ combinations to their C0 control characters.
	 */
	testb	$0x10, KB_SHIFT
	jz	2f
	cmpb	$'a', %al
	jb	1f
	cmpb	$'z', %al
	jbe	keyboard_control_ascii
1:
	cmpb	$'@', %al
	jb	2f
	cmpb	$'_', %al
	ja	2f
keyboard_control_ascii:
	andb	$0x1f, %al
2:
	call	keyboard_ctrl_xfer
	movw	KB_TAIL, %bx
	movw	%ax, (%bx)
	addw	$2, %bx
	cmpw	$KB_BUF_END, %bx
	jb	3f
	movw	$KB_BUF, %bx
3:
	movw	%bx, KB_TAIL
	incb	KB_COUNT
	jmp	keyboard_done

keyboard_break:
	notb	%ah
	andb	%ah, KB_KEY_STATE(%bx)
	cmpb	$0xf0, %ch
	je	keyboard_shift_break
	cmpb	$0xfd, %ch
	je	keyboard_shift_break
	cmpb	$0xf1, %ch
	jb	keyboard_done
	cmpb	$0xf5, %ch
	jae	keyboard_done
	movb	%ch, %cl
	andb	$0x07, %cl
	movb	$0x01, %al
	shlb	%cl, %al
	notb	%al
	andb	%al, KB_SHIFT
	jmp	keyboard_done
keyboard_shift_break:
	andb	$0xfe, KB_SHIFT

keyboard_done:
	movb	$0x20, %al
	outb	%al, $PIC1_CMD
	popw	%ds
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
	iret

/*
 * INT 18h: keyboard and text-display BIOS.  These are the core calls used
 * by DOS; unsupported graphics calls intentionally return unchanged.
 */
int18:
	pushw	%ds
	pushw	%ax
	xorw	%ax, %ax
	movw	%ax, %ds
	popw	%ax
	cmpb	$0x00, %ah
	je	int18_key_wait
	cmpb	$0x01, %ah
	je	int18_key_peek
	cmpb	$0x02, %ah
	je	int18_shift
	cmpb	$0x03, %ah
	je	int18_kbd_reset
	cmpb	$0x04, %ah
	je	int18_key_state
	cmpb	$0x05, %ah
	je	int18_key_poll
	cmpb	$0x06, %ah
	je	int18_buffer_reset
	cmpb	$0x07, %ah
	je	int18_shift_key_wait
	cmpb	$0x08, %ah
	je	int18_shift_key_peek
	cmpb	$0x09, %ah
	je	int18_make_key_data
	cmpb	$0x0a, %ah
	je	int18_mode_set
	cmpb	$0x0b, %ah
	je	int18_mode_get
	cmpb	$0x0c, %ah
	je	int18_text_start
	cmpb	$0x0d, %ah
	je	int18_text_stop
	cmpb	$0x0e, %ah
	je	int18_text_area
	cmpb	$0x10, %ah
	je	int18_cursor_type
	cmpb	$0x11, %ah
	je	int18_cursor_start
	cmpb	$0x12, %ah
	je	int18_cursor_stop
	cmpb	$0x13, %ah
	je	int18_cursor_position
	cmpb	$0x14, %ah
	je	int18_font_read
	cmpb	$0x16, %ah
	je	int18_text_clear
	cmpb	$0x1a, %ah
	je	int18_gaiji_register
	cmpb	$0x30, %ah
	je	int18_crt_mode_set
	cmpb	$0x31, %ah
	je	int18_hires_status
	cmpb	$0x40, %ah
	je	int18_graph_start
	cmpb	$0x41, %ah
	je	int18_graph_stop
	cmpb	$0x42, %ah
	je	int18_graph_area
	cmpb	$0x43, %ah
	je	int18_graph_palette
	cmpb	$0x4d, %ah
	je	int18_pegc_mode
	jmp	int18_return

int18_key_wait:
	sti
1:
	cmpb	$0, KB_COUNT
	jne	2f
	hlt
	jmp	1b
2:
	call	key_dequeue
	jmp	int18_return

int18_key_peek:
	pushw	%si
	xorb	%bh, %bh
	cmpb	$0, KB_COUNT
	je	1f
	movw	KB_HEAD, %si
	movw	(%si), %ax
	movb	$1, %bh
1:
	popw	%si
	jmp	int18_return

int18_shift:
	movb	KB_SHIFT, %al
	jmp	int18_return

int18_kbd_reset:
	pushw	%es
	pushw	%ax
	xorw	%ax, %ax
	movw	%ax, %es
	call	keyboard_init
	popw	%ax
	popw	%es
	jmp	int18_return

int18_key_state:
	pushw	%bx
	xorb	%bh, %bh
	movb	%al, %bl
	andb	$0x0f, %bl
	movb	KB_KEY_STATE(%bx), %ah
	popw	%bx
	jmp	int18_return

int18_key_poll:
	xorb	%bh, %bh
	cmpb	$0, KB_COUNT
	je	1f
	call	key_dequeue
	movb	$1, %bh
1:
	jmp	int18_return

int18_buffer_reset:
	movb	$0, KB_COUNT
	movw	$KB_BUF, KB_HEAD
	movw	$KB_BUF, KB_TAIL
	jmp	int18_return

/*
 * Extended keyboard calls documented by the PC-9800 BIOS reference.
 * AH=07h consumes a key (and waits just like AH=00h), while AH=08h only
 * senses the head of the queue.  Both return the shift snapshot in BL.
 */
int18_shift_key_wait:
	sti
1:
	cmpb	$0, KB_COUNT
	jne	2f
	hlt
	jmp	1b
2:
	call	key_dequeue
	movb	KB_SHIFT, %bl
	jmp	int18_return

int18_shift_key_peek:
	pushw	%si
	xorw	%ax, %ax
	cmpb	$0, KB_COUNT
	je	1f
	movw	KB_HEAD, %si
	movw	(%si), %ax
1:
	movb	KB_SHIFT, %bl
	popw	%si
	jmp	int18_return

/*
 * AH=09h creates the BIOS key-data pair from AL=scan code and BL=shift
 * state without touching the queue.  It uses the same JIS ascii/shift
 * tables as the IRQ path so callers get identical characters, and the
 * CTRL conversion below matches the queue path as well.
 */
int18_make_key_data:
	pushw	%bx
	pushw	%si
	pushw	%dx
	/*
	 * Move the caller's inputs to the translator's: AH = scan code
	 * (bit 7 stripped, as the previous implementation did) and DL =
	 * shift state.
	 */
	movb	%bl, %dl
	movb	%al, %ah
	andb	$0x7f, %ah
	xorb	%al, %al
	call	keyboard_ascii_translate
	/* CTRL is bit four, matching the direct state maintained by IRQ1. */
	testb	$0x10, %dl
	jz	3f
	cmpb	$'a', %al
	jb	2f
	cmpb	$'z', %al
	jbe	4f
2:
	cmpb	$'A', %al
	jb	3f
	cmpb	$'_', %al
	ja	3f
4:
	andb	$0x1f, %al
3:
	/*
	 * Apply the same Ctrl+XFER encoding as the IRQ queue path, using the
	 * caller's shift state in DL, so AH=09h returns B500h for Ctrl+XFER.
	 */
	call	keyboard_ctrl_xfer
	popw	%dx
	popw	%si
	popw	%bx
	jmp	int18_return

int18_mode_set:
	/*
	 * Bit 7 is the Xa-class 31-kHz capability latch and bit 6 is the
	 * CRT type, not part of the mode value supplied by callers.  NEC
	 * Windows writes AL=00h while taking ownership of the display;
	 * replacing the whole byte makes NTDETECT later see a pre-Xa CRT.
	 * NEC firmware preserves both bits (84h becomes 80h).
	 */
	andb	$0x3f, %al
	andb	$0xc0, CRT_MODE
	orb	%al, CRT_MODE
	call	dipsw_crt_mode
	/*
	 * Program the text GDC mode 1 from the mode value.  The helper
	 * lives after the fixed option-ROM entries so this call cannot
	 * move them.  The reprogramming resets the display partitions;
	 * restore the 24+1 split so the FEP status row keeps working.
	 */
	call	text_mode1_set
	call	text_areas_init
	jmp	int18_return

int18_mode_get:
	movb	CRT_MODE, %al
	jmp	int18_return

int18_text_start:
	pushw	%ax
	movb	$0x0d, %al
	outb	%al, $GDC_TEXT_CMD
	popw	%ax
	jmp	int18_return

int18_text_stop:
	pushw	%ax
	movb	$0x0c, %al
	outb	%al, $GDC_TEXT_CMD
	popw	%ax
	jmp	int18_return

/*
 * AH=0Eh -- set the first text display area.
 *
 * DX is a byte offset in text VRAM; the master GDC consumes a word address.
 * Its SCROLL descriptor encodes the line count shifted left by four.  The
 * Xa-class 31-kHz mode selected by CRT_MODE bit 7 has 400 raster lines,
 * otherwise the legacy mode has 200.  Clear the remaining three descriptors
 * exactly as the firmware service does, so stale split-screen areas cannot
 * survive a mode change.  Windows 2000's real-mode loader calls this service
 * with DX=0 before clearing the startup display.
 */
int18_text_area:
	pushw	%ax
	pushw	%cx
	pushw	%dx

	movw	%dx, %ax
	shrw	$1, %ax
	movw	%ax, 0x0548
	movw	$0x0c80, %cx		/* 200 << 4 */
	testb	$0x80, CRT_MODE
	jz	1f
	movw	$0x1900, %cx		/* 400 << 4 */
1:
	movw	%cx, 0x054a

	movw	%ax, %dx
	movb	$0x70, %al		/* SCROLL */
	outb	%al, $GDC_TEXT_CMD
	movb	%dl, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	%dh, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	%cl, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	%ch, %al
	outb	%al, $GDC_TEXT_PARAM
	xorb	%al, %al
	movw	$12, %cx
2:
	outb	%al, $GDC_TEXT_PARAM
	loop	2b

	popw	%dx
	popw	%cx
	popw	%ax
	jmp	int18_return

int18_cursor_type:
	pushw	%ax
	andb	$0x01, %al
	shlb	$5, %al
	movb	%al, CRT_CURSOR		/* 00h/20h: clears the visibility bit */
	call	gdc_cursor_form
	popw	%ax
	jmp	int18_return

int18_cursor_start:
	orb	$0x40, CRT_CURSOR
	call	gdc_cursor_form
	jmp	int18_return

int18_cursor_stop:
	andb	$0xbf, CRT_CURSOR
	call	gdc_cursor_form
	jmp	int18_return

int18_cursor_position:
	pushw	%ax
	pushw	%dx
	movw	%dx, %ax
	shrw	$1, %ax
	movw	$GDC_TEXT_CMD, %dx
	pushw	%ax
	movb	$0x49, %al		/* CSRW */
	outb	%al, %dx
	popw	%ax
	movw	$GDC_TEXT_PARAM, %dx
	outb	%al, %dx
	movb	%ah, %al
	outb	%al, %dx
	xorb	%al, %al
	outb	%al, %dx
	popw	%dx
	popw	%ax
	jmp	int18_return

int18_text_clear:
	pushw	%ax
	pushw	%cx
	pushw	%di
	pushw	%es
	movw	$0xa000, %ax
	movw	%ax, %es
	xorw	%di, %di
	movb	%dl, %al
	xorb	%ah, %ah
	movw	$0x1000, %cx
	rep	stosw
	movw	$0xa200, %ax
	movw	%ax, %es
	xorw	%di, %di
	movb	%dh, %al
	movw	$0x0ff0, %cx
1:
	stosb
	incw	%di
	loop	1b
	popw	%es
	popw	%di
	popw	%cx
	popw	%ax
	jmp	int18_return

int18_hires_status:
	/*
	 * Xa7-class machines expose the 31-kHz display status extension.
	 * AL bits 3/2 report the available/current horizontal rate; BH encodes
	 * the current screen selection.  The power-on 640x400 mode is 31 kHz,
	 * screen zero, 25 text rows.
	 */
	movb	$0x0c, %al
	movb	$0x01, %bh
	jmp	int18_return

/*
 * The graphics display has its own (slave) uPD7220.  Windows 95 draws its
 * startup bitmap directly into the planar VRAM, then uses these BIOS calls
 * to make that layer visible.  Leaving AH=40h as a no-op makes a successful
 * boot look like a black-screen hang.
 */
int18_graph_start:
	pushw	%ax
	movb	$0x0d, %al		/* START */
	outb	%al, $GDC_GRAPH_CMD
	orb	$0x80, CRT_GRAPH_MODE
	popw	%ax
	jmp	int18_return

int18_graph_stop:
	pushw	%ax
	movb	$0x0c, %al		/* STOP */
	outb	%al, $GDC_GRAPH_CMD
	andb	$0x7f, CRT_GRAPH_MODE
	popw	%ax
	jmp	int18_return

/*
 * AH=42h -- select the display bank, colour mode and GDC display area.
 *
 * CH bits 7:6 encode NONE/UPPER/LOWER/ALL as documented by the 1992 BIOS
 * reference.  The uPD7220 SCROLL descriptor stores a word address in bits
 * 0..17 and the line count in bits 20..29.  A 640x200 half-screen therefore
 * uses 0C800000h (or starts at word 1F40h for UPPER), while the native
 * 640x400 ALL screen uses 19000000h.  Programming this descriptor is
 * essential for older games: they draw through VRAM directly and rely on
 * the BIOS call to make that memory the displayed surface.
 */
int18_graph_area:
	pushw	%ax
	pushw	%dx

	/* Select display VRAM bank from CH bit 4. */
	movb	%ch, %al
	shrb	$4, %al
	andb	$0x01, %al
	outb	%al, $GDC_DISPLAY_BANK

	/* CH bit 5 selects monochrome (1) versus colour (0). */
	testb	$0x20, %ch
	jnz	1f
	movb	$0x02, %al
	outb	%al, $GDC_MODE_1
	movb	$0x04, %al
	outb	%al, $GDC_MODE_2
	jmp	2f
1:
	movb	$0x03, %al
	outb	%al, $GDC_MODE_1
	movb	$0x05, %al
	outb	%al, $GDC_MODE_2

2:
	/*
	 * Switching from a 200-line half screen to the Xa7 native 400-line
	 * ALL screen changes the slave GDC clock, SYNC stream and pitch.  The
	 * NEC BIOS also records that transition in PRXDUPD (054Dh).  Merely
	 * changing SCROLL leaves the GDC on the old 40-word pitch and produces
	 * a black screen in YU-NO after its display-selection prompt.
	 */
	movb	%ch, %al
	andb	$0xc0, %al
	cmpb	$0xc0, %al
	jne	6f

	/*
	 * Xa7's BIOS first stops the slave sequencer and loads the 400-line
	 * timing while it is still in the old clock mode.  It then changes
	 * the clock flip-flops, selects SLAVE again, and reloads the timing.
	 * Some direct-GDC software depends on the complete transition rather
	 * than merely on the final SYNC and PITCH register contents.
	 */
	movb	$0x05, %al
	outb	%al, $GDC_GRAPH_CMD

	movb	$0x0e, %al		/* SYNC */
	outb	%al, $GDC_GRAPH_CMD
	movw	$(gdc_slave_sync_400 - FD80_FILE_BASE), %dx
	pushw	%si
	movw	%dx, %si
	movw	$8, %dx
7:
	movb	%cs:(%si), %al
	outb	%al, $GDC_GRAPH_PARAM
	incw	%si
	decw	%dx
	jnz	7b
	popw	%si

	movb	$0x83, %al
	outb	%al, $GDC_MODE_2
	movb	$0x85, %al
	outb	%al, $GDC_MODE_2

	movb	$0x6e, %al		/* SLAVE */
	outb	%al, $GDC_GRAPH_CMD
	movb	$0x0e, %al		/* SYNC */
	outb	%al, $GDC_GRAPH_CMD
	movw	$(gdc_slave_sync_400 - FD80_FILE_BASE), %dx
	pushw	%si
	movw	%dx, %si
	movw	$8, %dx
11:
	movb	%cs:(%si), %al
	outb	%al, $GDC_GRAPH_PARAM
	incw	%si
	decw	%dx
	jnz	11b
	popw	%si

	movb	$0x47, %al		/* PITCH */
	outb	%al, $GDC_GRAPH_CMD
	movb	$80, %al
	outb	%al, $GDC_GRAPH_PARAM

	movb	$0x46, %al		/* ZOOM */
	outb	%al, $GDC_GRAPH_CMD
	xorb	%al, %al
	outb	%al, $GDC_GRAPH_PARAM

	/*
	 * Clear the 200-line compatibility mode.  This is the critical part
	 * of selecting ALL: without it only the upper half of Suika3's
	 * 640x400 surface is scanned out, hiding its message window.
	 */
	movb	$0x08, %al
	outb	%al, $GDC_MODE_1

	movb	$0x4b, %al		/* CSRFORM */
	outb	%al, $GDC_GRAPH_CMD
	xorb	%al, %al
	outb	%al, $GDC_GRAPH_PARAM

	/*
	 * The documented 200-to-400-line transition changes 70h to 7Ch.
	 * Do not XOR bit 2 again on a repeated AH=42h call: games are free to
	 * reselect ALL while already in the 400-line mode.
	 */
	movb	0x054d, %al
	andb	$0x24, %al
	cmpb	$0x20, %al
	jne	10f
	xorb	$0x04, 0x054d
10:
	orb	$0x08, 0x054d

6:
	movb	$0x70, %al		/* SCROLL */
	outb	%al, $GDC_GRAPH_CMD
	movb	%ch, %al
	andb	$0xc0, %al
	cmpb	$0x40, %al
	je	3f			/* UPPER: word 1F40h, 200 lines */
	cmpb	$0xc0, %al
	je	4f			/* ALL: word 0000h, 400 lines */

	/* LOWER (and the reserved 00b encoding): word 0000h, 200 lines. */
	xorb	%al, %al
	outb	%al, $GDC_GRAPH_PARAM
	outb	%al, $GDC_GRAPH_PARAM
	movb	$0x80, %al
	outb	%al, $GDC_GRAPH_PARAM
	movb	$0x0c, %al
	outb	%al, $GDC_GRAPH_PARAM
	jmp	5f

3:
	movb	$0x40, %al
	outb	%al, $GDC_GRAPH_PARAM
	movb	$0x1f, %al
	outb	%al, $GDC_GRAPH_PARAM
	movb	$0x80, %al
	outb	%al, $GDC_GRAPH_PARAM
	movb	$0x0c, %al
	outb	%al, $GDC_GRAPH_PARAM
	jmp	5f

4:
	xorb	%al, %al
	outb	%al, $GDC_GRAPH_PARAM
	outb	%al, $GDC_GRAPH_PARAM
	outb	%al, $GDC_GRAPH_PARAM
	movb	$0x59, %al
	outb	%al, $GDC_GRAPH_PARAM

	/*
	 * Complete the Xa7 BIOS's ALL-screen transition.  In particular,
	 * clear the second display partition through TEXTW before START.
	 * Suika3 assumes this postcondition and otherwise leaves its lower
	 * message plane outside the active GDC partition.
	 */
	movb	$0x20, %al		/* WRITE, replace mode */
	outb	%al, $GDC_GRAPH_CMD
	movb	$0x78, %al		/* TEXTW: clear partition 2 address */
	outb	%al, $GDC_GRAPH_CMD
	xorb	%al, %al
	outb	%al, $GDC_GRAPH_PARAM
	outb	%al, $GDC_GRAPH_PARAM
	movb	$0x0d, %al		/* START */
	outb	%al, $GDC_GRAPH_CMD
	movb	$0x05, %al
	outb	%al, $GDC_GRAPH_CMD
	movb	$0x0f, %al		/* restore timing and enable display */
	outb	%al, $GDC_GRAPH_CMD
	movb	$0x02, %al
	outb	%al, $GDC_GRAPH_PARAM
	movb	$0x01, %al
	outb	%al, $GDC_MODE_2

5:
	/* Publish the selected LOWER/UPPER/ALL class in CRT_BIOS bits 1:0. */
	andb	$0xfc, 0x0597
	movb	%ch, %al
	shrb	$6, %al
	cmpb	$3, %al
	jne	8f
	movb	$2, %al
	jmp	9f
8:
	cmpb	$2, %al
	jne	9f
	xorb	%al, %al
9:
	orb	%al, 0x0597

	/*
	 * For half-screen modes the cursor-form command is still needed.
	 * ALL already programmed the NEC BIOS's single zero parameter
	 * before SCROLL above.
	 */
	movb	%ch, %al
	andb	$0xc0, %al
	cmpb	$0xc0, %al
	je	12f
	movb	$0x4b, %al		/* CSRFORM */
	outb	%al, $GDC_GRAPH_CMD
	xorb	%al, %al
	outb	%al, $GDC_GRAPH_PARAM
	outb	%al, $GDC_GRAPH_PARAM
	outb	%al, $GDC_GRAPH_PARAM
12:
	popw	%dx
	popw	%ax
	jmp	int18_return

gdc_slave_sync_400:
	.byte	0x02, 0x4e, 0x07, 0x25, 0x87, 0x07, 0x90, 0x65

/*
 * AH=43h -- load the eight digital-palette entries from UCW+4.
 * The four UCW bytes pack the colour numbers as (6,7), (4,5), (2,3),
 * (0,1) in their high/low nibbles, while the A8h/AAh/ACh/AEh registers
 * interleave them as (3,7), (1,5), (2,6), (0,4); the bytes therefore
 * cannot be copied verbatim and are repacked nibble by nibble, the
 * same way the NEC firmware does it.
 */
int18_graph_palette:
	pushw	%ax
	pushw	%bx
	pushw	%cx
	pushw	%dx
	movb	$4, %cl
	movw	$GDC_PALETTE_0, %dx
	movb	6(%bx), %ah
	movb	4(%bx), %al
	shlb	%cl, %al
	shrw	%cl, %ax
	outb	%al, %dx
	addw	$2, %dx
	movb	7(%bx), %ah
	movb	5(%bx), %al
	shlb	%cl, %al
	shrw	%cl, %ax
	outb	%al, %dx
	addw	$2, %dx
	movb	4(%bx), %ah
	movb	6(%bx), %al
	shrb	%cl, %al
	rolw	%cl, %ax
	outb	%al, %dx
	addw	$2, %dx
	movb	5(%bx), %ah
	movb	7(%bx), %al
	shrb	%cl, %al
	rolw	%cl, %ax
	outb	%al, %dx
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
	jmp	int18_return

/*
 * Program the text GDC cursor form.  CRT_CURSOR bit 6 is the BIOS cursor
 * visibility state; bit 5 selects steady (1) versus blinking (0).  Keep the
 * visibility flag out of CRT_MODE because 0000:053Ch bit 6 is the bus-visible
 * CRT type (0 = standard, 1 = high-resolution), which applications such as VZ
 * use to size their text plane.
 */
gdc_cursor_form:
	pushw	%ax
	pushw	%bx
	pushw	%dx
	movw	$GDC_TEXT_CMD, %dx
	movb	$0x4b, %al		/* CSRFORM */
	outb	%al, %dx
	movw	$GDC_TEXT_PARAM, %dx
	movb	CRT_RASTER, %al
	testb	$0x40, CRT_CURSOR
	jz	1f
	orb	$0x80, %al
1:
	outb	%al, %dx
	movb	CRT_CURSOR, %al
	andb	$0xbf, %al		/* bit 6 is the visibility flag, not CSRFORM data */
	outb	%al, %dx
	movb	CRT_RASTER, %bl
	shlb	$3, %bl
	addb	$3, %bl
	movb	%bl, %al
	outb	%al, %dx
	popw	%dx
	popw	%bx
	popw	%ax
	ret

int18_return:
	popw	%ds
	iret

key_dequeue:
	pushw	%bx
	movw	KB_HEAD, %bx
	movw	(%bx), %ax
	addw	$2, %bx
	cmpw	$KB_BUF_END, %bx
	jb	1f
	movw	$KB_BUF, %bx
1:
	movw	%bx, KB_HEAD
	decb	KB_COUNT
	popw	%bx
	ret

/*
 * INT 1Ah public entry.
 *
 * The legacy BIOS ABI exposes a second entry exactly 19h bytes beyond the
 * vector target.  MS-DOS temporarily hooks INT 1Ah and chains AH=10h by
 * jumping directly to that address, after making the same two-word save
 * frame as the original handler.  Keep that fixed layout even though the
 * first free implementation treats the legacy service as a no-op.
 */
int1a:
	cmpb	$0xb1, %ah
	je	int1a_pci
	cmpb	$0xb4, %ah
	je	int1a_pci
	pushw	%ds
	pushw	%dx
	jmp	int1a_legacy_entry

	.fill	0x19 - (. - int1a), 1, 0x90
int1a_legacy_entry:
	/*
	 * NEC DOS's temporary INT 1Ah wrapper enters this fixed +19h entry
	 * after PUSH DS, PUSH DX.  Preserve that two-word private calling
	 * convention while implementing the documented printer calls.
	 */
	cmpb	$0x10, %ah
	je	int1a_printer_init
	cmpb	$0x11, %ah
	je	int1a_printer_write
	cmpb	$0x12, %ah
	je	int1a_printer_status
	cmpb	$0x14, %ah
	je	int1a_printer_write
	cmpb	$0x15, %ah
	je	int1a_printer_write
	cmpb	$0x16, %ah
	je	int1a_printer_init
	cmpb	$0x30, %ah
	je	int1a_printer_write_buffer
	jmp	int1a_legacy_return

int1a_printer_init:
	/*
	 * Normal-mode 8255: port A output, port B input, port C output.
	 * Keep PSTB inactive after mode selection.  The emulated PPI latches
	 * the data even when no host printer backend is configured.
	 */
	movw	$PRINTER_CONTROL, %dx
	movb	$0x82, %al
	outb	%al, %dx
	movb	$0x07, %al		/* port-C bit 3 set: PSTB inactive */
	outb	%al, %dx
	movb	$0x01, %ah		/* data transmission possible */
	jmp	int1a_legacy_return

int1a_printer_write:
	call	printer_write_byte
	movb	$0x01, %ah
	jmp	int1a_legacy_return

int1a_printer_status:
	movb	$0x01, %ah
	jmp	int1a_legacy_return

int1a_printer_write_buffer:
	jcxz	2f
1:
	movb	%es:(%bx), %al
	call	printer_write_byte
	incw	%bx
	loop	1b
2:
	xorb	%ah, %ah

int1a_legacy_return:
	popw	%dx
	popw	%ds
	iret

printer_write_byte:
	pushw	%ax
	pushw	%dx
	movw	$PRINTER_DATA, %dx
	outb	%al, %dx
	movw	$PRINTER_CONTROL, %dx
	movb	$0x06, %al		/* PSTB active */
	outb	%al, %dx
	movb	$0x07, %al		/* PSTB inactive */
	outb	%al, %dx
	popw	%dx
	popw	%ax
	ret

int1a_pci:
	/*
	 * The same free BIOS also runs on non-PCI pc9801.  Report the PCI
	 * function as unsupported there instead of banking the IDE ROM into
	 * D8000 and jumping into its unrelated dispatch table.
	 */
	pushw	%bp
	movw	%sp, %bp
	pushw	%ax
	pushw	%dx
	movl	$0x80000000, %eax
	movw	$PCI_CONF_ADDR, %dx
	outl	%eax, %dx
	movw	$PCI_CONF_DATA, %dx
	inl	%dx, %eax
	cmpl	$0xffffffff, %eax
	jne	1f
	popw	%dx
	popw	%ax
	movb	$0x81, %ah
	orw	$0x0001, 6(%bp)
	popw	%bp
	iret
1:
	popw	%dx
	popw	%ax
	popw	%bp
	pushw	%ax
	pushw	%dx
	movw	$PCI_ROM_SELECT, %dx
	movb	$0x01, %al
	outb	%al, %dx
	popw	%dx
	popw	%ax
	ljmp	$0xd800, $0x001b

/*
 * INT 1Bh disk dispatcher.
 *
 * The two machine types dispatch differently, and the entry
 * selects between them at runtime with the PCI host-bridge probe
 * (see pci_present): the firmwares they model diverged on exactly
 * this point.  The PC-9821 path (int1b_genuine) is the genuine NEC
 * two-stage scheme.  What follows here is the PC-9801 path, which
 * keeps the fork's legacy routing.
 *
 * AL=10h/20h/30h/40h/50h/70h/90h names a floppy interface.  The
 * 20h (640-KiB) and 50h classes are the legacy device codes early
 * FD loaders use for every call; NEC firmware serves them from
 * the floppy BIOS as well.
 *
 * Class 00h is split by AH bit 4.  The fixed-disk boot chain
 * (the DOS IPL and kernel) issues its INT 1Bh requests with
 * class 00h and AH=06h (READ) or AH=46h (DMA READ), neither of
 * which sets bit 4.  Legacy FD loaders use class 00h with
 * AH=56h for READ, which sets bit 4.  Routing all of class 00h
 * to the floppy handler breaks hard-disk boot (the kernel
 * load fails); routing all of it to the fixed disk breaks the
 * legacy loaders.  Fixed-disk requests retain
 * the private option-ROM frame documented in ide.S.  The first floppy
 * increment implements INITIALIZE (AH low nibble 3), SENSE (4), and READ
 * (6), including both the PC-98 1.2-MiB and 1.44-MiB formats.
 *
 * The segment the frame is published with is the IDE ROM's
 * D800h, unless the POST registration table names another
 * owner for class 0 or 8 (int1b_legacy_target): a ROM that
 * claims a fixed-disk class at POST serves it at runtime too.
 */
int1b:
	/*
	 * Software INT clears IF on entry, but the NEC disk dispatcher
	 * immediately reenables interrupts before saving its frame.  Windows
	 * IOS performs many BIOS reads while calibrating the timer; keeping IF
	 * clear throughout every polled PIO transfer starves IRQ0 and leads to
	 * the IOS protection-error path even though the sectors are correct.
	 * The dispatcher also promises forward string direction to option ROMs.
	 */
	sti
	cld
	call	pci_present
	jnz	int1b_genuine	/* PCI host bridge present: PC-9821 */
	pushw	%ax
	andb	$0xf0, %al
	cmpb	$0x00, %al
	jne	2f
	testb	$0x10, %ah
	jnz	1f			/* class 00h + AH bit 4: legacy floppy */
	jmp	3f			/* class 00h, bare AH: fixed disk */
2:
	cmpb	$0x10, %al
	je	1f
	cmpb	$0x20, %al
	je	1f
	cmpb	$0x30, %al
	je	1f
	cmpb	$0x40, %al
	je	1f
	cmpb	$0x50, %al
	je	1f
	cmpb	$0x70, %al
	je	1f
	cmpb	$0x90, %al
	je	1f
3:
	popw	%ax
	/*
	 * The option-ROM ABI enters with DS=0000h.  Besides giving the disk
	 * BIOS access to the work area, the NEC dispatcher publishes the
	 * active ROM entry in 04ACh before every transfer.  IOS inspects this
	 * cell when it decides whether the native IDE path can replace the
	 * real-mode mapper.  boot_entry temporarily uses the same cell for the
	 * IPL address, so it must not be left pointing at 1FC0:0000.
	 */
	pushw	%ds
	pushw	%bx
	xorw	%bx, %bx
	movw	%bx, %ds
	movw	$0x0018, 0x04ac
	call	int1b_legacy_target
	nop
	nop
	nop
	popw	%bx
	popw	%ds
	jmp	int1b_rom_frame
1:
	popw	%ax
	jmp	fdd_int1b

/*
 * Floppy INT 1Bh frame.  The caller's FLAGS word is at BP+6 after saving BP;
 * update it explicitly because IRET otherwise restores the incoming carry.
 * Saved AX and BX are patched for the documented AH status and SENSE result.
 */
fdd_int1b:
	pushw	%bp
	movw	%sp, %bp
	pushw	%ax			/* BP-2 */
	pushw	%bx			/* BP-4 */
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%di
	pushw	%ds
	pushw	%es

	/* The work area (FDD_XFER_*, FDD_FRAME_SAVE) is addressed
	 * DS-relative; run the handler with DS=0 like the NEC BIOS.
	 * The caller's DS is in the frame and is restored on return. */
	pushw	%ax
	xorw	%ax, %ax
	movw	%ax, %ds
	popw	%ax

	movb	%ah, %al
	andb	$0x0f, %al
	cmpb	$0x03, %al
	je	fdd_int1b_init
	/*
	 * PC-88 derived loaders issue INITIALIZE as AH=10h,
	 * which the low-nibble dispatch would otherwise reject, making their
	 * retry loops spin forever.
	 */
	testb	%al, %al
	je	fdd_int1b_init
	cmpb	$0x04, %al
	je	fdd_int1b_sense
	cmpb	$0x06, %al
	je	fdd_int1b_read
	cmpb	$0x05, %al
	je	fdd_int1b_write
	cmpb	$0x07, %al
	je	fdd_int1b_recalibrate
	cmpb	$0x0a, %al
	je	fdd_int1b_read_id
	cmpb	$0x0d, %al
	je	fdd_int1b_format
	cmpb	$0x0e, %al
	je	fdd_int1b_mode_set
	jmp	fdd_int1b_bad_command

fdd_int1b_init:
	movb	-2(%bp), %al
	call	fdd_initialize
	jc	fdd_int1b_not_ready
	/*
	 * On the NEC BIOS, function 0 with the SEEK bit (AH=1xh) is
	 * a seek to the cylinder in CL, not just an initialise:
	 * PC-88 derived loaders position the drive this way and
	 * then read with a C byte that only names the sector ID to
	 * match.  Record the position; reads without the SEEK bit
	 * are issued at it.
	 */
	movb	-1(%bp), %al		/* original AH */
	andb	$0x1f, %al
	cmpb	$0x10, %al		/* function 0 with SEEK bit? */
	jne	fdd_int1b_success
	movb	-6(%bp), %bl		/* original CL: cylinder */
	xorb	%dh, %dh
	movb	-2(%bp), %al
	call	fdd_seek_track
	jc	fdd_int1b_io_error
	movb	-2(%bp), %al
	andw	$3, %ax
	movw	%ax, %si
	movb	%bl, FDD_POS(%si)
	jmp	fdd_int1b_success

fdd_int1b_sense:
	movb	-2(%bp), %al
	call	fdd_initialize
	jc	fdd_int1b_not_ready
	movb	-2(%bp), %al
	call	fdd_read_id
	jc	fdd_int1b_not_ready
	cmpb	$3, %ch
	ja	fdd_int1b_io_error
	/*
	 * The plain SENSE form returns ready (01h).  NEC DOS uses the high-bit
	 * media-check form (C4h) and expects 0Dh for a 2HD medium; returning
	 * only 01h makes it classify a 1.44-MiB disk as an incompatible format.
	 * BX is preserved in both forms.
	 */
	testb	$0x80, -1(%bp)
	jz	1f
	movb	$0x0d, -1(%bp)
	jmp	2f
1:
	movb	$0x01, -1(%bp)
2:
	andw	$0xfffe, 6(%bp)
	jmp	fdd_int1b_return

fdd_int1b_recalibrate:
	movb	-2(%bp), %al
	call	fdd_initialize
	jc	fdd_int1b_not_ready
	movb	-2(%bp), %al
	call	fdd_recalibrate
	jc	fdd_int1b_io_error
	movb	-2(%bp), %al
	andw	$3, %ax
	movw	%ax, %si
	movb	$0, FDD_POS(%si)
	jmp	fdd_int1b_success

fdd_int1b_read_id:
	movb	-2(%bp), %al
	call	fdd_initialize
	jc	fdd_int1b_not_ready
	testb	$0x10, -1(%bp)		/* public SEEK bit */
	jz	1f
	movb	-6(%bp), %bl		/* requested cylinder */
	movb	-7(%bp), %dh		/* requested head */
	movb	-2(%bp), %al
	call	fdd_seek_track
	jc	fdd_int1b_io_error
	movb	-2(%bp), %al
	andw	$3, %ax
	movw	%ax, %si
	movb	%bl, FDD_POS(%si)
1:
	movb	-2(%bp), %al
	call	fdd_read_id
	jc	fdd_int1b_io_error
	movw	%cx, -6(%bp)		/* CH=N, CL=C */
	movw	%dx, -8(%bp)		/* DH=H, DL=R */
	jmp	fdd_int1b_success

fdd_int1b_read:
	jmp	fdd_read_impl

fdd_int1b_write:
	jmp	fdd_write_impl

fdd_int1b_format:
	movb	-2(%bp), %al
	call	fdd_initialize
	jc	fdd_int1b_not_ready

	movw	0(%bp), %di		/* ES:caller BP -> CHRN table */
	movw	-4(%bp), %si		/* caller BX -> table byte count */
	movb	-5(%bp), %bh		/* original CH -> N */
	movb	-6(%bp), %bl		/* original CL -> cylinder */
	movw	-8(%bp), %dx		/* original DH=head, DL=fill byte */
	movb	$15, %ah
	cmpb	$2, %bh
	jne	1f
	movb	-2(%bp), %al
	andb	$0xf0, %al
	cmpb	$0x30, %al
	jne	2f
	movb	$18, %ah
	jmp	2f
1:
	movb	$8, %ah
	cmpb	$3, %bh
	jne	fdd_int1b_bad_parameter
2:
	xorw	%cx, %cx
	movb	%ah, %cl
	shlw	$2, %cx
	cmpw	%cx, %si
	jb	fdd_int1b_bad_parameter
	movb	-2(%bp), %al
	call	fdd_format_one
	jc	fdd_int1b_io_error
	jmp	fdd_int1b_success

fdd_int1b_success:
	movb	$0x00, -1(%bp)
	andw	$0xfffe, 6(%bp)
	jmp	fdd_int1b_return

fdd_int1b_bad_command:
	movb	$0x40, -1(%bp)
	jmp	fdd_int1b_error
fdd_int1b_bad_parameter:
	movb	$0x20, -1(%bp)
	jmp	fdd_int1b_error
fdd_int1b_not_ready:
	movb	$0x60, -1(%bp)
	jmp	fdd_int1b_error
fdd_int1b_io_error:
	movb	$0xd0, -1(%bp)
fdd_int1b_error:
	orw	$0x0001, 6(%bp)

fdd_int1b_return:
	popw	%es
	popw	%ds
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
	popw	%bp
	iret

/*
 * POST probe for the floppy unit map published at 055Ch.
 *
 * SENSE DRIVE STATUS is answered by the controller for every unit,
 * present or not: ST3's FAULT bit is set only when no drive is attached
 * to the unit, and it does not depend on whether a medium is inserted.
 * Poll all four units and record each one that answers without FAULT,
 * so a drive that is empty at power-on is still published and a medium
 * inserted into it later is accepted by guests.
 */
fdd_probe_units:
	pushw	%ax
	pushw	%bx
	pushw	%cx
	xorw	%bx, %bx		/* BH = unit being probed, BL = unit map */
	movb	$0x01, %cl		/* CL = map bit for unit BH */
1:
	movb	%bh, %al		/* public unit, 1-MiB device class */
	call	fdd_initialize
	movb	$0x04, %al		/* SENSE DRIVE STATUS */
	call	fdd_fifo_write
	jc	2f
	movb	%bh, %al		/* head 0, unit */
	call	fdd_fifo_write
	jc	2f
	call	fdd_fifo_read		/* ST3 */
	jc	2f
	testb	$0x80, %al		/* FAULT: no drive on this unit */
	jnz	2f
	orb	%cl, %bl
2:
	incb	%bh
	shlb	$1, %cl
	cmpb	$0x04, %bh
	jb	1b
	movb	%bl, 0x055c
	popw	%cx
	popw	%bx
	popw	%ax
	ret

/*
 * Configure the 1-MiB interface, select the requested drive's 1.44-MiB
 * personality when AL=3xh, spin the motor, and select non-DMA operation
 * through SPECIFY.  Do not pulse reset for every request: QEMU correctly
 * reports the resulting ready-change state, which must be sensed before a
 * command can proceed.  PIO keeps this free BIOS independent of the
 * still-unimplemented BIOS DMA setup.
 */
fdd_initialize:
	pushw	%ax
	movb	%al, %ah
	andb	$0xf0, %ah
	pushw	%dx
	call	fdd_drain_results
	movw	$FDC_MODE, %dx
	movb	$0x07, %al		/* 1-MiB ports, FDD order, motor control */
	outb	%al, %dx

	movw	$FDC_MODE144, %dx
	andb	$0x03, %al
	shlb	$5, %al
	orb	$0x10, %al		/* enable programming, selected drive */
	cmpb	$0x30, %ah
	jne	1f
	orb	$0x01, %al		/* selected drive, 1.44 MiB */
1:
	outb	%al, %dx

	movw	$FDC_CTRL, %dx
	movb	$0x88, %al		/* nRESET and motor; polled PIO, no IRQ/DMA */
	outb	%al, %dx

	movb	$0x03, %al		/* SPECIFY */
	call	fdd_fifo_write
	jc	2f
	movb	$0xdf, %al
	call	fdd_fifo_write
	jc	2f
	movb	$0x03, %al		/* HLT=1, ND=1 */
	call	fdd_fifo_write
2:
	popw	%dx
	popw	%ax
	ret

/*
 * Read the physical ID of the currently inserted medium.
 *
 * Input: AL=public unit.  Output: CH=N, CL=C, DH=H, DL=R, CF status.
 * READ ID is used by
 * SENSE so a 1.44-MiB disk in a 1-MiB-interface drive reports 512-byte
 * sectors instead of being mistaken for the traditional 1024-byte format.
 */
fdd_read_id:
	pushw	%bp
	movw	%sp, %bp
	pushw	%ax
	pushw	%bx

	movb	$0x4a, %al		/* READ ID, MFM */
	call	fdd_fifo_write
	jc	fdd_read_id_done
	movb	-2(%bp), %al
	andb	$0x03, %al
	call	fdd_fifo_write
	jc	fdd_read_id_done

	call	fdd_fifo_read
	jc	fdd_read_id_done
	movb	%al, %bl		/* ST0 */
	call	fdd_fifo_read		/* ST1 */
	jc	fdd_read_id_done
	call	fdd_fifo_read		/* ST2 */
	jc	fdd_read_id_done
	call	fdd_fifo_read		/* C */
	jc	fdd_read_id_done
	movb	%al, %cl
	call	fdd_fifo_read		/* H */
	jc	fdd_read_id_done
	movb	%al, %dh
	call	fdd_fifo_read		/* R */
	jc	fdd_read_id_done
	movb	%al, %dl
	call	fdd_fifo_read
	jc	fdd_read_id_done
	movb	%al, %ch		/* N */
	testb	$0xc0, %bl
	jz	1f
	stc
	jmp	fdd_read_id_done
1:
	clc
fdd_read_id_done:
	popw	%bx
	popw	%ax
	popw	%bp
	ret

/*
 * Complete a seek-like command by polling SENSE INTERRUPT STATUS.  The
 * public BIOS uses polled PIO, so the PC-98 interrupt gate remains closed.
 */
fdd_sense_interrupt:
	pushw	%bx
	movb	$0x08, %al
	call	fdd_fifo_write
	jc	2f
	call	fdd_fifo_read		/* ST0 */
	jc	2f
	movb	%al, %bl
	testb	$0x08, %bl		/* Not Ready: let the caller answer 60h */
	jz	fdd_sense_interrupt_nr_checked
	movb	$1, FDD_XFER_NR
fdd_sense_interrupt_nr_checked:
	call	fdd_fifo_read		/* present cylinder */
	jc	2f
	testb	$0xc0, %bl
	jnz	2f
	clc
	jmp	3f
2:
	stc
3:
	popw	%bx
	ret

/* Input AL=public unit. */
fdd_recalibrate:
	pushw	%ax
	pushw	%cx
	movb	%al, %cl
	movb	$0x07, %al
	call	fdd_fifo_write
	jc	1f
	movb	%cl, %al
	andb	$0x03, %al
	call	fdd_fifo_write
	jc	1f
	call	fdd_sense_interrupt
1:
	popw	%cx
	popw	%ax
	ret

/* Input AL=public unit, BL=cylinder, DH=head. */
fdd_seek_track:
	pushw	%ax
	pushw	%cx
	movb	%al, %cl
	movb	$0x0f, %al
	call	fdd_fifo_write
	jc	1f
	movb	%dh, %al
	shlb	$2, %al
	movb	%cl, %ah
	andb	$0x03, %ah
	orb	%ah, %al
	call	fdd_fifo_write
	jc	1f
	movb	%bl, %al
	call	fdd_fifo_write
	jc	1f
	call	fdd_sense_interrupt
1:
	popw	%cx
	popw	%ax
	ret

/*
 * Read one physical sector.
 *
 * Inputs: BL=C, BH=N, DH=H, DL=R, AH=EOT, CX=byte count, ES:DI=buffer.
 * Output: AL=N from the command result, CF status; DI advances by CX.
 */
fdd_read_one:
	pushw	%bp
	movw	%sp, %bp
	pushw	%ax			/* preserve EOT at BP-1 */
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si

	movb	$0x46, %al		/* READ DATA, MFM, single track */
	call	fdd_fifo_write
	jc	fdd_read_one_done
	movb	%dh, %al
	shlb	$2, %al		/* head plus drive 0 */
	movb	-2(%bp), %ah
	andb	$0x03, %ah
	orb	%ah, %al
	call	fdd_fifo_write
	jc	fdd_read_one_done
	movb	%bl, %al
	call	fdd_fifo_write
	jc	fdd_read_one_done
	movb	%dh, %al
	call	fdd_fifo_write
	jc	fdd_read_one_done
	movb	%dl, %al
	call	fdd_fifo_write
	jc	fdd_read_one_done
	movb	%bh, %al
	call	fdd_fifo_write
	jc	fdd_read_one_done
	/*
	 * With PIO there is no DMA terminal-count signal to stop the command.
	 * End this command at the requested sector; the outer BIOS loop advances
	 * CHS for multi-sector requests.
	 */
	movb	%dl, %al
	call	fdd_fifo_write
	jc	fdd_read_one_done
	movb	$0x1b, %al		/* GPL */
	call	fdd_fifo_write
	jc	fdd_read_one_done
	movb	$0xff, %al
	testb	%bh, %bh
	jnz	6f
	movb	%cl, %al		/* DTL is meaningful when N == 0 */
6:
	call	fdd_fifo_write
	jc	fdd_read_one_done

	/*
	 * An invalid CHS enters result phase immediately (DIO=1, NONDMA=0).
	 * Drain that result instead of mistaking its seven bytes for payload.
	 */
	movw	$FDC_MSR, %dx
	inb	%dx, %al
	testb	$0x20, %al
	jnz	1f
	call	fdd_fifo_read
	jc	fdd_read_one_done
	movb	%al, %bl
	movw	$6, %cx
4:
	call	fdd_fifo_read
	jc	fdd_read_one_done
	loop	4b
	stc
	jmp	fdd_read_one_done

1:
	call	fdd_fifo_read
	jc	fdd_read_one_done
	testw	%si, %si
	jz	4f
	stosb
	decw	%si
	jmp	5f
4:
	/* The public DTL may stop in mid-sector; drain the physical remainder. */
5:
	loop	1b

	/* Seven result bytes: remember ST0 and return the final N byte. */
	/* (ST0 is in BL below; NR gets its own flag for the error tail.) */
	call	fdd_fifo_read
	jc	fdd_read_one_done
	movb	%al, %bl
	movw	$5, %cx
2:
	call	fdd_fifo_read
	jc	fdd_read_one_done
	loop	2b
	call	fdd_fifo_read
	jc	fdd_read_one_done
	testb	$0x08, %bl		/* Not Ready is not an I/O error */
	jz	fdd_read_one_nr_checked
	movb	$1, FDD_XFER_NR
fdd_read_one_nr_checked:
	testb	$0xc0, %bl
	jz	3f
	stc
	jmp	fdd_read_one_done
3:
	clc
fdd_read_one_done:
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	movb	-1(%bp), %ah
	movw	%bp, %sp
	popw	%bp
	ret

/*
 * Write one physical sector.
 *
 * Inputs are the same as fdd_read_one, with ES:DI as the source buffer and
 * AL carrying the public unit number.  DI advances by CX.
 */
fdd_write_one:
	pushw	%bp
	movw	%sp, %bp
	pushw	%ax			/* EOT/unit at BP-1/BP-2 */
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si

	movb	$0x45, %al		/* WRITE DATA, MFM, single track */
	call	fdd_fifo_write
	jc	fdd_write_one_done
	movb	%dh, %al
	shlb	$2, %al
	movb	-2(%bp), %ah
	andb	$0x03, %ah
	orb	%ah, %al
	call	fdd_fifo_write
	jc	fdd_write_one_done
	movb	%bl, %al
	call	fdd_fifo_write
	jc	fdd_write_one_done
	movb	%dh, %al
	call	fdd_fifo_write
	jc	fdd_write_one_done
	movb	%dl, %al
	call	fdd_fifo_write
	jc	fdd_write_one_done
	movb	%bh, %al
	call	fdd_fifo_write
	jc	fdd_write_one_done
	/* See fdd_read_one: one PIO command must end at the current sector. */
	movb	%dl, %al
	call	fdd_fifo_write
	jc	fdd_write_one_done
	movb	$0x1b, %al
	call	fdd_fifo_write
	jc	fdd_write_one_done
	movb	$0xff, %al
	testb	%bh, %bh
	jnz	6f
	movb	%cl, %al
6:
	call	fdd_fifo_write
	jc	fdd_write_one_done

1:
	testw	%si, %si
	jz	4f
	movb	%es:(%di), %al
	incw	%di
	decw	%si
	jmp	5f
4:
	xorb	%al, %al		/* partial-sector writes are zero-filled */
5:
	call	fdd_fifo_write
	jc	fdd_write_one_done
	loop	1b

	/* Seven result bytes: save ST0 and discard ST1/ST2/C/H/R/N. */
	call	fdd_fifo_read
	jc	fdd_write_one_done
	movb	%al, %bl
	movw	$6, %cx
2:
	call	fdd_fifo_read
	jc	fdd_write_one_done
	loop	2b
	testb	$0xc0, %bl
	jz	3f
	stc
	jmp	fdd_write_one_done
3:
	clc
fdd_write_one_done:
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	movb	-1(%bp), %ah
	movw	%bp, %sp
	popw	%bp
	ret

/*
 * Format one track using the caller's standard CHRN descriptor table.
 *
 * Inputs: AL=public unit, AH=sector count, BH=N, DH=head, DL=fill byte,
 *         CX=descriptor byte count, ES:DI=CHRN table.
 */
fdd_format_one:
	pushw	%bp
	movw	%sp, %bp
	pushw	%ax			/* sector count/unit at BP-1/BP-2 */
	pushw	%bx
	pushw	%cx
	pushw	%dx

	movb	$0x4d, %al		/* FORMAT TRACK, MFM */
	call	fdd_fifo_write
	jc	fdd_format_one_done
	movb	%dh, %al
	shlb	$2, %al
	movb	-2(%bp), %ah
	andb	$0x03, %ah
	orb	%ah, %al
	call	fdd_fifo_write
	jc	fdd_format_one_done
	movb	%bh, %al
	call	fdd_fifo_write
	jc	fdd_format_one_done
	movb	-1(%bp), %al		/* sectors per track */
	call	fdd_fifo_write
	jc	fdd_format_one_done
	movb	$0x1b, %al		/* GPL */
	call	fdd_fifo_write
	jc	fdd_format_one_done
	movb	%dl, %al		/* fill byte */
	call	fdd_fifo_write
	jc	fdd_format_one_done

1:
	movb	%es:(%di), %al
	incw	%di
	call	fdd_fifo_write
	jc	fdd_format_one_done
	loop	1b

	call	fdd_fifo_read
	jc	fdd_format_one_done
	movb	%al, %bl
	movw	$6, %cx
2:
	call	fdd_fifo_read
	jc	fdd_format_one_done
	loop	2b
	testb	$0xc0, %bl
	jz	3f
	stc
	jmp	fdd_format_one_done
3:
	clc
fdd_format_one_done:
	popw	%dx
	popw	%cx
	popw	%bx
	movw	%bp, %sp
	popw	%bp
	ret

/* Wait for command-direction RQM and write AL to the uPD765A FIFO. */
fdd_fifo_write:
	pushw	%cx
	pushw	%dx
	movb	%al, %ah
	movw	$FDC_MSR, %dx
	movw	$0xffff, %cx
1:
	inb	%dx, %al
	andb	$0xc0, %al
	cmpb	$0x80, %al
	je	2f
	loop	1b
	stc
	jmp	3f
2:
	movw	$FDC_FIFO, %dx
	movb	%ah, %al
	outb	%al, %dx
	clc
3:
	popw	%dx
	popw	%cx
	ret

/* Wait for result/data-direction RQM and return the FIFO byte in AL. */
fdd_fifo_read:
	pushw	%cx
	pushw	%dx
	movw	$FDC_MSR, %dx
	movw	$0xffff, %cx
1:
	inb	%dx, %al
	andb	$0xc0, %al
	cmpb	$0xc0, %al
	je	2f
	loop	1b
	stc
	jmp	3f
2:
	movw	$FDC_FIFO, %dx
	inb	%dx, %al
	clc
3:
	popw	%dx
	popw	%cx
	ret

/*
 * Floppy IPL.  Sector 18 exists on a 1.44-MiB disk, but not on either the
 * native 8x1024-byte PC-98 format or the 15x512-byte 1.2-MiB format.  Probe
 * it first, then use result N to distinguish the two AL=90h sector sizes.
 *
 * PC-98 firmware does not require the IBM PC 55AA boot-sector signature.
 * A successful sector read is the bootability criterion for every format.
 */
fdd_boot:
	movw	$FDC_CTRL, %dx
	inb	%dx, %al
	testb	$0x10, %al
	jz	fdd_boot_failed

	movb	$0x30, %al
	call	fdd_initialize
	jc	fdd_boot_failed
	movw	$0x07c0, %ax
	movw	%ax, %es
	xorw	%di, %di
	xorw	%bx, %bx
	movb	$2, %bh
	movw	$0x0012, %dx		/* probe C=0, H=0, R=18 */
	movw	$512, %cx
	movw	%cx, %si		/* bytes to store */
	movb	$18, %ah
	call	fdd_read_one
	jnc	fdd_boot_144m

	/*
	 * 1-MiB interface.  READ ID reports the medium's real sector size,
	 * so 2HD (1024), 2DD (512) and the PC-88-style 256-byte tracks used
	 * by PC-88 ports all boot from the same probe.  The old N=2
	 * trick cannot be used with D88 images, where the FDC rejects a
	 * size code that does not match the recorded sector.
	 */
	movb	$0x90, %al
	call	fdd_initialize
	jc	fdd_boot_failed
	call	fdd_read_id		/* CH=N, CL=C, DH=H, DL=R */
	jc	fdd_boot_failed

	movb	%ch, %ah		/* AH = N */
	movw	$128, %cx
	movb	%ah, %bl
7:
	testb	%bl, %bl
	jz	8f
	shlw	$1, %cx
	decb	%bl
	jmp	7b
8:
	movb	%ah, %bh		/* BH = N, BL = C = 0 */
	xorw	%dx, %dx
	incb	%dl			/* DH = H = 0, DL = R = 1 */
	movw	$0x1fe0, %ax
	movw	%ax, %es
	xorw	%di, %di
	movw	%cx, %si		/* bytes to store */
	movw	$0x0090, %ax		/* unit 0, 1-MiB interface */
	call	fdd_read_one
	jc	fdd_boot_failed

	movb	$0x90, %al
	jmp	fdd_boot_enter

fdd_boot_144m:
	movb	$0x30, %al
	call	fdd_initialize
	jc	fdd_boot_failed
	movw	$0x1fe0, %ax
	movw	%ax, %es
	xorw	%di, %di
	xorw	%bx, %bx
	movb	$2, %bh
	movw	$0x0001, %dx
	movw	$512, %cx
	movw	%cx, %si		/* bytes to store */
	movb	$18, %ah
	call	fdd_read_one
	jc	fdd_boot_failed
	movb	$0x30, %al
	/* fall through to the common IPL entry */

	/*
	 * Enter the floppy IPL with the register state the stock firmware
	 * provides: the IPL is loaded at 1FE0:0000, DS and ES are 0000h so
	 * the IPL reads the BIOS work area (BOOT_DEVICE at 0584h and its
	 * neighbours) through them, the remaining general registers are
	 * zero, and interrupts are enabled.  AL carries the boot-device
	 * byte into this tail only so it can be published in the work
	 * area first; the IPL itself is entered with AX = 0000h.
	 */
fdd_boot_enter:
	xorw	%cx, %cx
	movw	%cx, %ds
	movb	%al, BOOT_DEVICE
	xorw	%ax, %ax
	movw	%ax, %es
	xorw	%bx, %bx
	xorw	%dx, %dx
	xorw	%si, %si
	xorw	%di, %di
	xorw	%bp, %bp
	cld
	sti
	ljmp	$0x1fe0, $0x0000

fdd_boot_failed:
	xorw	%ax, %ax
	movw	%ax, %ds
	stc
	ret

/*
 * Calendar/timer service.
 *
 * AH=00h returns the six-byte format documented by the PC-9800 BIOS
 * reference:
 *
 *   year, (month << 4 | weekday), day, hour, minute, second
 *
 * All numeric fields except weekday are packed BCD.  The uPD4990A shifts
 * the reverse byte order, least-significant bit first.
 */
int1c:
	cmpb	$0x00, %ah
	je	int1c_read_calendar
	cmpb	$0x01, %ah
	je	int1c_write_calendar
	cmpb	$0x02, %ah
	je	int1c_set_single_timer
	cmpb	$0x03, %ah
	je	int1c_cancel_event
	cmpb	$0x04, %ah
	je	int1c_set_event
	cmpb	$0x05, %ah
	je	int1c_set_event
	cmpb	$0x06, %ah
	je	int1c_beep
	cmpb	$0x80, %ah
	je	int1c_read_hrtimer
	cmpb	$0x81, %ah
	je	int1c_write_hrtimer
	iret

int1c_read_calendar:
	pushw	%ax
	pushw	%cx
	pushw	%dx
	pushw	%di
	movw	%bx, %di
	addw	$5, %di

	/* Latch a coherent time sample on the falling edge of STB. */
	movb	$0x0b, %al		/* TIMEREAD command | STB */
	outb	%al, $CALENDAR_CMD
	movb	$0x03, %al		/* TIMEREAD command */
	outb	%al, $CALENDAR_CMD

	/* uPD4993A mode prefixes the ordinary 48-bit stream with four bits. */
	movw	$4, %cx
1:
	movb	$0x13, %al		/* TIMEREAD | CLK */
	outb	%al, $CALENDAR_CMD
	movb	$0x03, %al
	outb	%al, $CALENDAR_CMD
	loop	1b

	movw	$6, %cx
2:
	pushw	%cx
	movw	$8, %cx
	xorb	%ah, %ah
3:
	inb	$SYSPPI_PORT_B, %al
	shrb	$1, %al
	rcrb	$1, %ah
	movb	$0x13, %al		/* TIMEREAD | CLK */
	outb	%al, $CALENDAR_CMD
	movb	$0x03, %al		/* falling CLK shifts the next bit */
	outb	%al, $CALENDAR_CMD
	loop	3b
	movb	%ah, %es:(%di)
	decw	%di
	popw	%cx
	loop	2b

	popw	%di
	popw	%dx
	popw	%cx
	popw	%ax
	iret

int1c_write_calendar:
	/*
	 * Shift the public six-byte buffer into the uPD4990A, least-significant
	 * bit first in the hardware order second..year, then issue TIMESET.
	 * The month/weekday byte is passed through unchanged.
	 */
	pushw	%ax
	pushw	%cx
	pushw	%dx
	pushw	%si
	movw	%bx, %si
	addw	$5, %si

	movb	$0x09, %al		/* SHIFT command | STB */
	outb	%al, $CALENDAR_CMD
	movb	$0x01, %al		/* capture SHIFT, reset serial input */
	outb	%al, $CALENDAR_CMD

	movw	$6, %cx
1:
	pushw	%cx
	movb	%es:(%si), %ah
	movw	$8, %cx
2:
	movb	$0x01, %al
	testb	$0x01, %ah
	jz	3f
	orb	$0x20, %al		/* DATA */
3:
	orb	$0x10, %al		/* rising CLK */
	outb	%al, $CALENDAR_CMD
	andb	$0xef, %al		/* falling CLK shifts the bit */
	outb	%al, $CALENDAR_CMD
	shrb	$1, %ah
	loop	2b
	decw	%si
	popw	%cx
	loop	1b

	movb	$0x0a, %al		/* TIMESET command | STB */
	outb	%al, $CALENDAR_CMD
	movb	$0x02, %al
	outb	%al, $CALENDAR_CMD

	popw	%si
	popw	%dx
	popw	%cx
	popw	%ax
	iret

int1c_set_single_timer:
	/*
	 * CX is a count of 10-ms ticks (zero denotes 65536); ES:BX is an IRET
	 * callback.  The low-resolution PC-98 BIOS reserves INT 07h for that
	 * callback, then the IRQ0 handler continues the interval through
	 * AH=03h, INT 1Ch after every non-final tick.
	 */
	pushw	%ds
	pushw	%dx
	xorw	%dx, %dx
	movw	%dx, %ds
	movw	%cx, TIMER_COUNT
	movb	$1, TIMER_ACTIVE
	movw	%bx, (4 * 0x07)
	movw	%es, (4 * 0x07 + 2)
	movb	$0x36, %al		/* channel 0, LSB/MSB, mode 3 */
	outb	%al, $PIT_CONTROL
	call	timer_program_10ms
	popw	%dx
	popw	%ds
	xorb	%ah, %ah
	iret

/*
 * High-resolution event timer.
 *
 * AH=04h installs a one-shot event and AH=05h a repeated event.  ES:BX
 * addresses the caller's twelve-byte parameter block:
 *
 *   +0/+2  BIOS link work
 *   +4     BIOS repeat work
 *   +6     interval in 10-ms units (0001h..ffffh)
 *   +8/+10 callback offset/segment
 *
 * Four requests may be active at once.  AH=03h cancels the exact ES:BX
 * block and returns AH=00h, or AH=ffh when it is not queued.
 */
int1c_cancel_event:
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%ds
	movw	%es, %dx
	xorw	%cx, %cx
	movw	%cx, %ds
	movw	$TIMER_EVENT_SLOTS, %si
	movw	$TIMER_EVENT_SLOT_COUNT, %cx
1:
	cmpb	$0, 8(%si)
	je	2f
	cmpw	%bx, (%si)
	jne	2f
	cmpw	%dx, 2(%si)
	jne	2f
	movb	$0, 8(%si)
	decb	TIMER_EVENT_ACTIVE
	xorb	%ah, %ah
	jmp	3f
2:
	addw	$TIMER_EVENT_SLOT_SIZE, %si
	loop	1b
	movb	$0xff, %ah
3:
	popw	%ds
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	iret

int1c_set_event:
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%di
	pushw	%ds
	movb	%ah, %dl
	movw	%es, %di
	xorw	%ax, %ax
	movw	%ax, %ds
	cmpw	$0, %es:6(%bx)
	je	6f

	/* Reusing a queued parameter block updates it in place. */
	movw	$TIMER_EVENT_SLOTS, %si
	movw	$TIMER_EVENT_SLOT_COUNT, %cx
1:
	cmpb	$0, 8(%si)
	je	2f
	cmpw	%bx, (%si)
	jne	2f
	cmpw	%di, 2(%si)
	je	4f
2:
	addw	$TIMER_EVENT_SLOT_SIZE, %si
	loop	1b

	/* Otherwise allocate the first inactive slot. */
	movw	$TIMER_EVENT_SLOTS, %si
	movw	$TIMER_EVENT_SLOT_COUNT, %cx
3:
	cmpb	$0, 8(%si)
	je	5f
	addw	$TIMER_EVENT_SLOT_SIZE, %si
	loop	3b
	jmp	6f
5:
	incb	TIMER_EVENT_ACTIVE
4:
	movw	%bx, (%si)
	movw	%di, 2(%si)
	movw	%es:6(%bx), %ax
	movw	%ax, 4(%si)
	movw	%ax, 6(%si)
	movw	$0, %es:(%bx)
	movw	$0, %es:2(%bx)
	movw	%ax, %es:4(%bx)
	movb	%dl, %al
	subb	$3, %al		/* AH=04h -> 1, AH=05h -> 2 */
	movb	%al, 8(%si)
	call	timer_program_10ms
	xorb	%ah, %ah
	jmp	7f
6:
	movb	$0xff, %ah
7:
	popw	%ds
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	iret

int1c_beep:
	/*
	 * CX is the duration in 10-ms ticks and DX is the requested frequency
	 * in hertz.  PIT channel 1 runs from 2.4576 MHz; active-low system-PPI
	 * port-C bit 3 connects it to the speaker.
	 */
	pushw	%ax
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%ds
	movw	%cx, %si
	movzwl	%dx, %ecx
	testl	%ecx, %ecx
	jnz	1f
	movl	$32, %ecx
1:
	movl	$2457600, %eax
	xorl	%edx, %edx
	divl	%ecx
	testl	%eax, %eax
	jnz	2f
	incl	%eax
2:
	cmpl	$0xffff, %eax
	jbe	3f
	movl	$0xffff, %eax
3:
	movw	%ax, %bx
	movb	$0x76, %al		/* channel 1, LSB/MSB, mode 3 */
	outb	%al, $PIT_CONTROL
	movw	%bx, %ax
	outb	%al, $0x73
	movb	%ah, %al
	outb	%al, $0x73

	xorw	%ax, %ax
	movw	%ax, %ds
	movw	%si, BEEP_COUNT
	movb	$0x06, %al		/* port C bit 3 reset: speaker on */
	outb	%al, $0x37
	call	timer_program_10ms

	popw	%ds
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
	iret

/*
 * PC-9821 high-resolution clock.
 *
 * The chipset maintains a 24-bit value at 0000:04F1h.  Bits 21:0 are
 * 1/32-second ticks since midnight and bits 23:22 are the modulo-four
 * elapsed-day field.  AH=80h exposes the clock as AL/CX/DX; AH=81h writes
 * the same representation.  Windows 9x probes these calls while bringing
 * up IOS, so silently treating them as unsupported changes its timing path.
 */
int1c_read_hrtimer:
	pushw	%ds
	xorw	%dx, %dx
	movw	%dx, %ds
	movl	0x04f1, %edx
	movl	%edx, %eax
	shrl	$16, %eax
	andw	$0x003f, %ax
	movw	%ax, %cx
	movb	0x04f3, %al
	shrb	$6, %al
	decb	%al
	andb	$0x03, %al
	popw	%ds
	iret

int1c_write_hrtimer:
	pushw	%ds
	pushw	%bx
	movb	%al, %bl
	xorw	%ax, %ax
	movw	%ax, %ds
	movw	%dx, 0x04f1
	movb	%cl, %al
	andb	$0x3f, %al
	andb	$0x03, %bl
	shlb	$6, %bl
	orb	%bl, %al
	movb	%al, 0x04f3
	popw	%bx
	popw	%ds
	iret

/*
 * Extended-memory and internal-event BIOS.
 *
 * AH=90h moves CX bytes between two 286-style descriptors at ES:BX+10h
 * and ES:BX+18h.  SI and DI are the respective 16-bit offsets.  A zero
 * count denotes 65536 bytes.  Windows 95 uses this service while preparing
 * the page directory that it will shortly load into CR3; treating INT 1Fh
 * as a no-op leaves those pages empty and causes an immediate triple fault
 * when paging is enabled.
 *
 * AH=80h..8fh are internal-event hooks.  With no resident hook installed,
 * the NEC BIOS acknowledges them by returning with carry clear.
 *
 * AH=9Ah is the PC-98 form of the APM BIOS interface.  Its AL function
 * numbers and register contract match the standard AX=53xx interface.  The
 * Xa7 firmware reports AX=0111h through AX=9A00h; the NEC Windows 9x
 * VPOWERD loader expects that PC-98 version encoding.  Windows 9x uses this
 * service to power the machine off, and Windows NT can use it through the
 * NT APM/Legacy Support driver.
 */
int1f:
	cmpb	$0x9a, %ah
	je	int1f_apm
	testb	$0x80, %ah
	jz	int1f_unchanged
	cmpb	$0x90, %ah
	je	int1f_move
	testb	$0x10, %ah
	jnz	int1f_unchanged
	pushw	%bp
	movw	%sp, %bp
	andw	$0xfffe, %ss:6(%bp)
	popw	%bp
	iret

int1f_unchanged:
	iret

int1f_apm:
	cmpb	$0x00, %al
	je	int1f_apm_installation
	cmpb	$0x07, %al
	je	int1f_apm_set_power
	cmpb	$0x0a, %al
	je	int1f_apm_power_status
	cmpb	$0x0b, %al
	je	int1f_apm_no_event
	cmpb	$0x0c, %al
	je	int1f_apm_get_state
	cmpb	$0x0e, %al
	je	int1f_apm_driver_version
	cmpb	$0x10, %al
	je	int1f_apm_capabilities

	/*
	 * Connect/disconnect, CPU busy/idle notification, restore defaults,
	 * power-management enable and engage/disengage are stateless in this
	 * firmware.  Accept them so an APM driver can complete its handshake.
	 */
	cmpb	$0x01, %al
	je	int1f_apm_success
	cmpb	$0x04, %al
	je	int1f_apm_success
	cmpb	$0x05, %al
	je	int1f_apm_idle
	cmpb	$0x06, %al
	je	int1f_apm_success
	cmpb	$0x08, %al
	je	int1f_apm_success
	cmpb	$0x09, %al
	je	int1f_apm_success
	cmpb	$0x0d, %al
	je	int1f_apm_success
	cmpb	$0x0f, %al
	je	int1f_apm_success
	movb	$0x09, %ah		/* unrecognised device/function */
	jmp	int1f_apm_error

int1f_apm_installation:
	movw	$0x0111, %ax		/* Xa7-compatible PC-98 APM version */
	movw	$0x504d, %bx		/* "PM" installation signature */
	xorw	%cx, %cx		/* no 16/32-bit protected-mode entry */
	jmp	int1f_apm_success

int1f_apm_idle:
	sti
	hlt
	jmp	int1f_apm_success

int1f_apm_set_power:
	cmpw	$0x0003, %cx		/* off */
	jne	int1f_apm_success
	cmpw	$0x0001, %bx		/* all BIOS-managed devices */
	je	1f
	cmpw	$0xffff, %bx
	jne	int1f_apm_bad_device
1:
	pushw	%ds
	pushw	%si
	pushw	%dx
	pushw	%cx
	pushw	%ax
	pushw	%cs
	popw	%ds
	movw	$(apm_shutdown_signature - FD80_FILE_BASE), %si
	movw	$BIOS_SHUTDOWN_PORT, %dx
	movw	$8, %cx
	cld
2:
	lodsb
	outb	%al, %dx
	loop	2b
	popw	%ax
	popw	%cx
	popw	%dx
	popw	%si
	popw	%ds
	/*
	 * QEMU exits asynchronously after the final byte.  On hardware without
	 * this emulated back end, park the CPU instead of returning to an OS
	 * which has already torn itself down.
	 */
	sti
3:
	hlt
	jmp	3b

int1f_apm_bad_device:
	movb	$0x09, %ah
	jmp	int1f_apm_error

int1f_apm_power_status:
	movw	$0xffff, %bx		/* AC and battery status unknown */
	movw	$0xffff, %cx
	movw	$0xffff, %dx
	jmp	int1f_apm_success

int1f_apm_no_event:
	movb	$0x80, %ah		/* no power-management event pending */
	jmp	int1f_apm_error

int1f_apm_get_state:
	xorw	%cx, %cx		/* ready/on */
	jmp	int1f_apm_success

int1f_apm_driver_version:
	movw	$0x0111, %ax
	jmp	int1f_apm_success

int1f_apm_capabilities:
	xorw	%bx, %bx		/* no batteries */
	xorw	%cx, %cx		/* no suspend/standby timer */

int1f_apm_success:
	pushw	%bp
	movw	%sp, %bp
	andw	$0xfffe, %ss:6(%bp)
	popw	%bp
	iret

int1f_apm_error:
	pushw	%bp
	movw	%sp, %bp
	orw	$0x0001, %ss:6(%bp)
	popw	%bp
	iret

apm_shutdown_signature:
	.ascii	"Shutdown"

int1f_move:
	pushw	%ds
	pushw	%es
	pushal

	/* Validate both initial offsets against their descriptor limits. */
	movzwl	%si, %eax
	movzwl	%es:0x10(%bx), %edx
	cmpl	%edx, %eax
	ja	int1f_move_error
	movzwl	%di, %eax
	movzwl	%es:0x18(%bx), %edx
	cmpl	%edx, %eax
	ja	int1f_move_error

	/*
	 * Build a temporary GDT on the caller's stack.  Giving DS and ES the
	 * actual source and destination descriptor bases lets the ordinary
	 * 16-bit MOVSB instruction reproduce the BIOS ABI's SI/DI wrap at the
	 * 64-KiB boundary.  This matters especially for CX=0, which means a
	 * complete 65536-byte transfer rather than no transfer.
	 *
	 * Stack scratch layout:
	 *   +00 old GDTR, +06 new GDTR, +12 null, +20 source, +28 destination,
	 *   +36 BIOS real-mode data cache
	 */
	movb	$0x02, %al
	outb	%al, $0xf6		/* release A20 */
	pushf
	cli
	subw	$44, %sp
	movw	%sp, %bp
	sgdt	%ss:0(%bp)

	movl	$0, %ss:12(%bp)
	movl	$0, %ss:16(%bp)

	movw	%es:0x10(%bx), %ax
	movw	%ax, %ss:20(%bp)
	movw	%es:0x12(%bx), %ax
	movw	%ax, %ss:22(%bp)
	movb	%es:0x14(%bx), %al
	movb	%al, %ss:24(%bp)
	movb	$0x92, %ss:25(%bp)
	movw	$0, %ss:26(%bp)

	movw	%es:0x18(%bx), %ax
	movw	%ax, %ss:28(%bp)
	movw	%es:0x1a(%bx), %ax
	movw	%ax, %ss:30(%bp)
	movb	%es:0x1c(%bx), %al
	movb	%al, %ss:32(%bp)
	movb	$0x92, %ss:33(%bp)
	movw	$0, %ss:34(%bp)

	/*
	 * The NEC transition helper leaves FS and GS loaded from a 64-KiB
	 * data descriptor based at 10000h.  They are 386 additions to this
	 * 286-era service and are intentionally not part of its saved frame.
	 */
	movw	$0xffff, %ss:36(%bp)
	movw	$0x0000, %ss:38(%bp)
	movb	$0x01, %ss:40(%bp)
	movb	$0x92, %ss:41(%bp)
	movw	$0x0000, %ss:42(%bp)

	movw	%ss, %ax
	movzwl	%ax, %eax
	shll	$4, %eax
	movzwl	%bp, %edx
	addl	%edx, %eax
	addl	$12, %eax
	movw	$31, %ss:6(%bp)
	movl	%eax, %ss:8(%bp)
	lgdt	%ss:6(%bp)

	movl	%cr0, %eax
	orl	$0x00000001, %eax
	movl	%eax, %cr0
	movw	$0x0008, %ax
	movw	%ax, %ds
	movw	$0x0010, %ax
	movw	%ax, %es
	movw	$0x0018, %ax
	movw	%ax, %fs
	movw	%ax, %gs
	movl	%cr0, %eax
	andl	$0xfffffffe, %eax
	movl	%eax, %cr0

	/*
	 * Reload CS after clearing PE before restoring the caller's segment
	 * registers.  Without this serialising far jump, QEMU continues the
	 * current protected-mode translation block and POP DS/ES below changes
	 * their visible selectors without restoring real-mode 64-KiB limits.
	 * Windows then returns from INT 1Fh with (for example) DS.limit=1000h
	 * and faults as soon as the loader touches the rest of its data segment.
	 *
	 * Keep the source and destination caches in DS/ES across the jump: the
	 * copy below deliberately uses their protected-mode bases.  They are
	 * normalised only by the saved POP ES/POP DS in int1f_move_return.
	 */
	ljmp	$BIOS_SEG, $(int1f_move_real - FD80_FILE_BASE)

int1f_move_real:
	lgdt	%ss:0(%bp)
	addw	$44, %sp

	cld
	testw	%cx, %cx
	jnz	1f
	movw	$0xffff, %cx
	rep movsb
	movsb
	jmp	2f
1:
	rep movsb
2:

	/* Match the PC-98 BIOS contract: the move leaves A20 masked. */
	movb	$0x03, %al
	outb	%al, $0xf6
	popf
	clc
	jmp	int1f_move_return

int1f_move_error:
	stc

int1f_move_return:
	popal
	popw	%es
	popw	%ds
	jc	1f
	pushw	%bp
	movw	%sp, %bp
	andw	$0xfffe, %ss:6(%bp)
	popw	%bp
	iret
1:
	pushw	%bp
	movw	%sp, %bp
	orw	$0x0001, %ss:6(%bp)
	popw	%bp
	iret

	/*
	 * Stable fixed-disk dispatcher entry used by PC-98 option ROMs.
	 *
	 * Keep this address independent of the main BIOS layout.  In
	 * particular, the free PC-9801-92 ROM chains non-SCSI INT 1Bh requests
	 * here just as the original ROM does with NEC firmware.  The real
	 * dispatcher is free to move as the BIOS grows.
	 */
	.org	(FD80_FILE_BASE + 0x17c0)
fixed_disk_int1b_entry:
	jmp	int1b

	/*
	 * Stable entry used by the free PC-9801-92 SCSI option ROM when it
	 * chains non-SCSI INT 1Bh requests back to the main BIOS.  Keep the
	 * Q98 marker immediately after the jump: the option ROM uses it to
	 * distinguish this ABI from the original Xa7 FD80:17C0h dispatcher.
	 * The fixed file offset 16FC4h maps to FD80:17C4h.
	 */
	.org	0x16fc4
int1b_option_chain:
	jmp	int1b
	.ascii	"Q98"

/*
 * SASI option-ROM gate helpers, islanded here because the main
 * BIOS body has no room before the fixed-address entries above.
 *
 * The board's ROM is a conventional C-Bus option ROM at D0000h,
 * with the 55h AAh signature at offset 9, an install entry at
 * offset 0Ch and an initialisation entry at offset 0Fh.  The
 * install entry takes BX pointing at the main BIOS template
 * cell, like the IDE ROM's; its one report byte there is
 * overwritten by the IDE install later in the same POST.  BX is
 * preserved around it so the caller's POST state is unchanged.
 * Initialisation installs the board's IRQ 9 handler and
 * publishes its units through the INITIALIZE service.
 */
sasi_rom_install:
	call	sasi_rom_present
	jnc	1f
	pushw	%bx
	movw	$0x04d8, %bx
	lcall	$SASI_ROM_SEG, $0x000c
	popw	%bx
1:
	ret

sasi_rom_init:
	call	sasi_rom_present
	jnc	1f
	lcall	$SASI_ROM_SEG, $0x000f
1:
	ret

sasi_rom_present:
	pushw	%ax
	pushw	%es
	movw	$SASI_ROM_SEG, %ax
	movw	%ax, %es
	cmpw	$0xaa55, %es:0x0009
	jne	1f
	stc
	jmp	2f
1:
	clc
2:
	popw	%es
	popw	%ax
	ret

	/*
	 * Plug and Play BIOS bi-modal runtime entry at FD80:1800h.
	 *
	 * The interface follows the 1.0A 16-bit C stack convention.  Both real
	 * mode and protected-mode callers pass 16-bit arguments; far pointers
	 * contain either real-mode segments or selectors.  All registers and
	 * FLAGS except AX are preserved as required by the specification.
	 */
	.org	0x17000
pnp_bios_entry:
	pushw	%bp
	movw	%sp, %bp
	pushf
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%di
	pushw	%ds
	pushw	%es

	/*
	 * Calls from real mode and a 16-bit protected-mode stack can address
	 * the argument frame through BP.  Windows 9x may instead use a 32-bit
	 * stack while calling this 16-bit entry point.  Preserve the complete
	 * stack offset in EDX in that case; truncating it to BP makes the BIOS
	 * fetch arguments from an unrelated location below 64 KiB.
	 *
	 * EDX is also useful for the 16-bit cases after zero extension, so all
	 * argument references below use an explicit SS:EDX address.  Unlike DI,
	 * it remains intact while Function 01h copies the node through ES:DI.
	 */
	movzwl	%bp, %edx
	movl	%cr0, %eax
	testb	$0x01, %al
	jz	1f
	movw	%ss, %ax
	larl	%ax, %eax
	jnz	1f
	testl	$0x00400000, %eax	/* stack descriptor B (32-bit) bit */
	jz	1f
	movl	%esp, %edx
	addl	$16, %edx		/* saved FLAGS, BX..ES after saved BP */
1:
	movw	%ss:6(%edx), %ax	/* Function */
	testw	%ax, %ax
	jz	pnp_get_num_nodes
	cmpw	$0x0001, %ax
	je	pnp_get_device_node
	cmpw	$0x0002, %ax
	je	pnp_set_device_node
	cmpw	$0x000b, %ax
	je	pnp_get_apm_id_table
	movw	$0x0082, %ax		/* FUNCTION_NOT_SUPPORTED */
	jmp	pnp_return

pnp_get_num_nodes:
	/*
	 * Function 00h:
	 *   far *NumNodes at +08h, far *NodeSize at +0Ch.
	 */
	ldsw	%ss:8(%edx), %bx
	movb	$1, (%bx)
	ldsw	%ss:12(%edx), %bx
	movw	$(pnp_apm_node_end - pnp_apm_node), (%bx)
	xorw	%ax, %ax		/* SUCCESS */
	jmp	pnp_return

pnp_get_device_node:
	/*
	 * Function 01h:
	 *   far *Node at +08h, far *buffer at +0Ch, Control at +10h.
	 * Only current (1) or next-boot (2) configuration is valid.
	 */
	movw	%ss:16(%edx), %ax
	cmpw	$0x0001, %ax
	je	1f
	cmpw	$0x0002, %ax
	je	1f
	movw	$0x0084, %ax		/* BAD_PARAMETER */
	jmp	pnp_return
1:
	ldsw	%ss:8(%edx), %bx
	cmpb	$0, (%bx)
	je	2f
	movw	$0x0083, %ax		/* INVALID_HANDLE */
	jmp	pnp_return
2:
	lesw	%ss:12(%edx), %di
	pushw	%cs
	popw	%ds
	movw	$(pnp_apm_node - FD80_FILE_BASE), %si
	movw	$(pnp_apm_node_end - pnp_apm_node), %cx
	cld
	rep	movsb

	/* Tell the caller that this was the final node. */
	ldsw	%ss:8(%edx), %bx
	movb	$0xff, (%bx)
	xorw	%ax, %ax		/* SUCCESS */
	jmp	pnp_return

pnp_set_device_node:
	/*
	 * Function 02h is mandatory when system-device nodes are present.
	 * The sole APM node has no resources and is neither configurable nor
	 * disableable, so its only valid configuration is already in effect.
	 * Accept that idempotent request for current and/or next boot.
	 */
	movw	%ss:8(%edx), %ax	/* Node value (not a pointer) */
	testb	%al, %al
	jnz	1f
	movw	%ss:14(%edx), %ax	/* Control */
	testw	$0xfffc, %ax
	jnz	2f
	testw	$0x0003, %ax
	jz	2f
	xorw	%ax, %ax		/* SUCCESS */
	jmp	pnp_return
1:
	movw	$0x0083, %ax		/* INVALID_HANDLE */
	jmp	pnp_return
2:
	movw	$0x0084, %ax		/* BAD_PARAMETER */
	jmp	pnp_return

pnp_get_apm_id_table:
	/*
	 * Function 0Bh is mandatory for an APM 1.1-or-later BIOS.  It maps
	 * power-managed motherboard devices to APM class/unit identifiers.
	 * This minimal BIOS exposes no individually managed devices, so the
	 * complete mapping table is empty.  PNP0C05 identifies the APM BIOS
	 * interface itself and is intentionally not such a mapping entry.
	 */
	ldsw	%ss:8(%edx), %bx	/* far *BufSize */
	movw	$0, (%bx)
	xorw	%ax, %ax		/* SUCCESS */

pnp_return:
	popw	%es
	popw	%ds
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popf
	popw	%bp
	lret

	/*
	 * Static APM BIOS system device, PNP0C05.  The three resource blocks
	 * contain only End Tags because the interface itself owns no I/O, IRQ,
	 * DMA or memory resource.  Attribute bits 1:0 mark it non-configurable
	 * and non-disableable.
	 */
pnp_apm_node:
	.word	pnp_apm_node_end - pnp_apm_node
	.byte	0x00			/* node handle */
	.byte	0x41, 0xd0, 0x0c, 0x05	/* compressed PNP0C05 */
	.byte	0x08, 0x00, 0x00	/* system peripheral */
	.word	0x0003			/* static, required device */
	.byte	0x79, 0x00		/* allocated-resource End Tag */
	.byte	0x79, 0x00		/* possible-resource End Tag */
	.byte	0x79, 0x00		/* compatible-ID End Tag */
pnp_apm_node_end:

	/*
	 * Unshifted common-key subset indexed by the PC-98 scan code delivered
	 * by the emulated keyboard.  Zero means "scan code only".  It used to
	 * occupy FD80:178F and overlapped the option-ROM ABI entry at 17C0h as
	 * the table grew; keep ordinary data outside that fixed entry now.
	 */
	.org	(FD80_FILE_BASE + 0x1900)
ascii_table:
	.byte	0x1b
	.ascii	"1234567890-^"
	.byte	'\\', 0x08, 0x09
	.ascii	"qwertyuiop@["
	.byte	0x0d
	.ascii	"asdfghjkl;:]"
	.ascii	"zxcvbnm,./"
	.byte	0x00, 0x20
ascii_table_end:

	/*
	 * Shifted counterpart of ascii_table, following the original
	 * PC-9801/9821 JIS key legends rather than a US layout: Shift+0
	 * stays '0', Shift+- is '=', Shift+^ is '`', Shift+@ is '~' and
	 * Shift+\ is '|'.  Both the IRQ queue path and INT 18h AH=09h use
	 * this table so DOS sees the same character either way.
	 */
shift_table:
	.byte	0x1b
	.byte	'!', '"', '#', '$', '%', '&', '\'', '(', ')', '0', '=', '`'
	.byte	'|', 0x08, 0x09
	.ascii	"QWERTYUIOP~{"
	.byte	0x0d
	.ascii	"ASDFGHJKL+*}"
	.ascii	"ZXCVBNM<>?"
	.byte	'_', 0x20

/*
 * Translate a scan code to ASCII using the PC-98 JIS tables.  In: AH =
 * PC-98 scan code, DL = shift state.  Out: AL = ASCII, or zero when the
 * code has no character.  (QEMU substitutes US tables in the ROM image
 * when the host keyboard layout is US; the firmware itself is JIS.)
 */
keyboard_ascii_translate:
	pushw	%bx
	movzbl	%ah, %ebx
	cmpb	$(ascii_table_end - ascii_table), %ah
	jae	9f
	movb	%cs:(ascii_table - FD80_FILE_BASE)(%bx), %al
	testb	$0x01, %dl
	jz	9f
	movb	%cs:(shift_table - FD80_FILE_BASE)(%bx), %al
9:
	popw	%bx
	ret

/*
 * Encode Ctrl+XFER (scan code 35h with CTRL) as B500h, matching real NEC
 * firmware.  The key-data word becomes AH=B5h/AL=00h; Japanese FEP drivers
 * such as NECAI watch for it and toggle the Japanese input mode.  It must
 * be applied before the word is queued, and only when CTRL is actually in
 * the shift byte, so plain XFER keeps its normal conversion meaning.
 * Placed after the fixed-address tables and pegc_probe to avoid .org
 * overflow.
 */
keyboard_ctrl_xfer:
	/*
	 * DL carries the shift state: IRQ1 loads KB_SHIFT into DL before the
	 * ASCII translation, and INT 18h AH=09h passes its caller's BL there.
	 * Testing DL keeps both paths consistent without touching the live
	 * shift byte that the AH=09h caller must not change.
	 */
	testb	$0x10, %dl
	jz	1f
	cmpb	$0x35, %ah		/* Ctrl+XFER -> B500h */
	jne	1f
	movw	$0xb500, %ax
1:
	ret

/*
 * Program the text GDC display partitions: the first 24 rows come from the
 * main text page and the 25th row is a separate status-line partition at
 * 1F00h (the last row of the second text page).  Japanese FEPs such as
 * NECAI write their mode indicator there, so displaying it requires this
 * split; a single 25-row partition would hide the second page.
 *
 * Each SCROLL descriptor is the start address in GDC word units followed by
 * the row count in raster lines shifted left by four.  A 16-line text row
 * therefore contributes 10h per row in 31-kHz/400-line mode and 08h per row
 * in the legacy 200-line mode.  Partition 1 starts at word 0F80h (byte
 * 1F00h) and covers one row.  Partitions 2 and 3 are cleared, matching the
 * firmware's "no stale split-screen areas" rule.
 *
 * Called from POST and from INT 18h AH=0Ah (text mode set).  INT 18h AH=0Eh
 * keeps its single-area behaviour for callers such as the Windows 2000
 * loader, which deliberately replaces the whole display area.
 *
 * The two-page text VRAM layout and the SCROLL descriptor are described in
 * the PC-9801 Programmer's Bible and the PC-9800 Technical Data Book; the
 * same 24+1 shape is programmed by np21w's bios0x18_0e.
 */
text_areas_init:
	pushw	%ax
	pushw	%bx
	pushw	%cx
	pushw	%dx
	movw	$0x0c00, %cx		/* 24 rows at 8 raster lines */
	movw	$0x0080, %bx		/* one status row at 8 raster lines */
	testb	$0x80, CRT_MODE
	jz	1f
	movw	$0x1800, %cx		/* 24 rows at 16 raster lines */
	movw	$0x0100, %bx		/* one status row at 16 raster lines */
1:
	movw	%cx, 0x054a

	movb	$0x70, %al		/* SCROLL */
	outb	%al, $GDC_TEXT_CMD
	xorw	%dx, %dx		/* partition 0 starts at 0000h */
	movb	%dl, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	%dh, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	%cl, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	%ch, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	$0x80, %al		/* partition 1: 1F00h (word 0F80h) */
	outb	%al, $GDC_TEXT_PARAM
	movb	$0x0f, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	%bl, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	%bh, %al
	outb	%al, $GDC_TEXT_PARAM
	xorb	%al, %al
	movw	$8, %cx
2:
	outb	%al, $GDC_TEXT_PARAM
	loop	2b

	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
	ret

/*
 * Program text GDC mode 1 from the mode value in AL.  Bit 2 selects
 * ATRSEL (0 = vertical-line attribute, 1 = simple graphic), bit 1 the
 * 40-column width and bit 3 KAC.  Leaving ATRSEL set after a mode change
 * turns vertical-line attributes into simple-graphic mosaics (FILMTN's
 * window frame), so AH=0Ah must update the register like the firmware.
 */
text_mode1_set:
	pushw	%ax
	pushw	%bx
	movb	%al, %bl
	movb	%bl, %al
	shrb	$2, %al
	andb	$0x01, %al		/* ATRSEL: register 0 */
	outb	%al, $GDC_MODE_1
	movb	%bl, %al
	shrb	$1, %al
	andb	$0x01, %al
	orb	$0x04, %al		/* column width: register 2 */
	outb	%al, $GDC_MODE_1
	movb	%bl, %al
	shrb	$3, %al
	andb	$0x01, %al
	orb	$0x0a, %al		/* KAC: register 5 */
	outb	%al, $GDC_MODE_1
	popw	%bx
	popw	%ax
	ret

/*
 * Publish PEGC in the BIOS work area only when the board acknowledges the
 * standard 256-colour enable flip-flop.  With -M pc9821,pegc=off the ITF has
 * already released the 16 MiB system space, so QEMU deliberately ignores the
 * enable request and the status bit stays clear.  Keep this helper after the
 * fixed-address tables so growth cannot move an option-ROM ABI entry.
 */
pegc_probe:
	pushw	%ax
	pushw	%dx
	andb	$0x7f, CRT_GRAPH_MODE + 1
	movb	$0x07, %al		/* unlock extended mode writes */
	outb	%al, $GDC_MODE_2
	movb	$0x21, %al		/* enable packed 256-colour mode */
	outb	%al, $GDC_MODE_2
	movw	$GDC_MODE_STATUS, %dx
	movb	$0x0a, %al		/* PEGC mode-presence selector */
	outb	%al, %dx
	inb	%dx, %al
	testb	$0x01, %al
	jz	1f
	orb	$0x80, CRT_GRAPH_MODE + 1
1:
	movb	$0x20, %al		/* leave the console in GDC mode */
	outb	%al, $GDC_MODE_2
	movb	$0x06, %al		/* protect extended mode writes */
	outb	%al, $GDC_MODE_2
	popw	%dx
	popw	%ax
	ret

/*
 * Convert a public INT 1Bh sector-size code into the FDC transfer form.
 *
 * Input:  BH = N (logical sector size 128 << N)
 * Output: BH = N passed to the FDC, CX = bytes per sector, AH = EOT,
 *         CF = 1 when N is unsupported.
 *
 * N=1 (256-byte sectors) is not a NEC format, but PC-88 ports
 * put 16 of them on a track and expect the BIOS to pass the
 * code through.  NEC's own media use N=2 (512) and N=3 (1024); N=0 keeps
 * the historical rounding up to 512 bytes.
 */
fdd_size_select:
	movw	$512, %cx
	cmpb	$2, %bh
	ja	1f
	cmpb	$1, %bh
	jne	2f
	movw	$256, %cx
	movb	$16, %ah
	clc
	ret
2:
	movb	$2, %bh
	movb	$18, %ah
	clc
	ret
1:
	cmpb	$3, %bh
	jne	3f
	shlw	$1, %cx
	movb	$8, %ah
	clc
	ret
3:
	stc
	ret

fdd_read_impl:
	movb	-2(%bp), %al		/* the caller's public unit, every call */
	movb	%al, FDD_XFER_UNIT
	call	fdd_initialize
	jc	fdd_int1b_not_ready

	/* ES:BP is the public buffer; BX is its byte count. */
	movw	0(%bp), %di
	movw	-4(%bp), %si
	movb	-5(%bp), %bh		/* original CH: sector-size code N */
	movb	-6(%bp), %bl		/* original CL: cylinder */
	movw	-8(%bp), %dx		/* original DH=head, DL=sector */
	movb	FDD_XFER_UNIT, %al
	movb	%al, FDD_XFER_UNIT
	movb	-1(%bp), %al		/* original AH: public SEEK bit */
	andb	$0x10, %al
	movb	%al, FDD_XFER_SEEK
	call	fdd_size_select
	jc	fdd_int1b_bad_parameter

	movb	$0, FDD_XFER_MOVED
	movb	$0, FDD_XFER_ERR
	movb	$0, FDD_XFER_NR

	/*
	 * PC-88 ports copy a whole track to 0x600 while their
	 * stack sits at 0x700, so the destination overlaps the caller's stack.
	 * The NEC BIOS works from its own stack; do the same here, because a
	 * push inside the data phase would otherwise be overwritten by the
	 * sector data (and the IRET frame with it).
	 */
	pushw	%ax
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%di
	pushw	%es
	xorl	%eax, %eax
	movw	%es, %ax
	shll	$4, %eax
	movzwl	%di, %ecx
	addl	%ecx, %eax		/* EAX = buffer start */
	movzwl	%si, %ecx
	addl	%eax, %ecx		/* ECX = buffer end */
	xorl	%edx, %edx
	movw	%ss, %dx
	shll	$4, %edx
	movzwl	%sp, %ebx
	addl	%ebx, %edx		/* EDX = stack top */
	leal	-0x40(%edx), %ebx
	cmpl	%edx, %eax
	jae	1f			/* buffer above the stack */
	cmpl	%ebx, %ecx
	jbe	1f			/* buffer below the stack */

	/* Overlap: copy the 12-word interrupt frame to a scratch area. */
	movw	%sp, %si
	addw	$0x0e, %si		/* frame begins above our 7 pushes */
	movw	%ss, %ax
	movw	%ax, %ds
	xorw	%ax, %ax
	movw	%ax, %es
	movw	$FDD_FRAME_SAVE, %di
	movw	$12, %cx
	rep	movsw
	xorw	%ax, %ax
	movw	%ax, %ds
	movw	%ss, FDD_FRAME_SAVE + 24	/* old SS */
	movw	%sp, %ax
	addw	$0x0e, %ax
	movw	%ax, FDD_FRAME_SAVE + 26	/* old SP */

	/* Prefer a stack directly above the buffer. */
	movzwl	FDD_FRAME_SAVE, %eax		/* buffer segment */
	shll	$4, %eax
	movzwl	FDD_FRAME_SAVE + 16, %ecx	/* buffer offset */
	addl	%ecx, %eax
	movzwl	FDD_FRAME_SAVE + 12, %ecx	/* byte count */
	addl	%ecx, %eax
	addl	$15, %eax
	andl	$-16, %eax
	cmpl	$0x9ef00, %eax
	jbe	2f
	/* No room above: place the stack below the buffer instead. */
	movzwl	FDD_FRAME_SAVE, %eax
	shll	$4, %eax
	movzwl	FDD_FRAME_SAVE + 16, %ecx
	addl	%ecx, %eax
	andl	$-16, %eax
	subl	$0x100, %eax
	cmpl	$0x800, %eax
	jb	3f
2:
	shrl	$4, %eax
	cli
	movw	%ax, %ss
	movw	$0x0100, %sp
	sti
	movb	$1, FDD_XFER_MOVED
	/* Reload the transfer registers from the saved frame. */
	movw	FDD_FRAME_SAVE, %ax
	movw	%ax, %es
	movw	FDD_FRAME_SAVE + 12, %si	/* byte count */
	movw	FDD_FRAME_SAVE + 10, %bx	/* CL=C, CH=N */
	movw	FDD_FRAME_SAVE + 8, %dx		/* DH=H, DL=R */
	movw	FDD_FRAME_SAVE + 16, %di	/* buffer offset */
	movb	FDD_FRAME_SAVE + 14, %al	/* public unit */
	movb	%al, FDD_XFER_UNIT
	call	fdd_size_select
	jmp	4f
3:
	/* Relocation impossible: keep the caller's stack. */
	popw	%es
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
	xorw	%ax, %ax
	movw	%ax, %ds
	jmp	4f
1:
	popw	%es
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
4:
	/*
	 * NEC drives are positional: a transfer runs at the position
	 * left by the last seek (or by the previous transfer), and
	 * its C byte only selects the sector ID to match.  Callers
	 * with the SEEK bit position the drive by C, as before;
	 * callers without it (PC-88 derived loaders) are issued at
	 * the recorded position instead.  The issued head is
	 * DH XOR AL bit 2 (NEC fdd_operate).
	 */
	pushw	%ax
	pushw	%si
	testb	$0x10, FDD_XFER_SEEK
	jnz	1f
	movb	FDD_XFER_UNIT, %al
	andw	$3, %ax
	movw	%ax, %si
	movb	FDD_POS(%si), %bl	/* issue cylinder = position */
1:
	movb	FDD_XFER_UNIT, %al
	andb	$4, %al
	shrb	$2, %al
	xorb	%al, %dh		/* effective head */
	popw	%si
	popw	%ax
40:
	testb	$0x10, FDD_XFER_SEEK
	jz	5f
	movb	FDD_XFER_UNIT, %al
	call	fdd_seek_track
	jc	7f
5:
	testw	%si, %si
	jz	6f
	movb	FDD_XFER_UNIT, %al
	call	fdd_read_one
	jc	7f
	cmpw	%cx, %si
	jbe	6f
	subw	%cx, %si

	/* Advance CHS according to the selected physical format. */
	incb	%dl
	cmpb	%ah, %dl
	jbe	40b
	movb	$1, %dl
	xorb	$1, %dh
	testb	%dh, %dh
	jnz	40b
	incb	%bl
	jmp	40b
6:
	jmp	8f
7:
	movb	$1, FDD_XFER_ERR
8:
	/* The transfer leaves the drive at the last cylinder used. */
	pushw	%ax
	pushw	%si
	movb	FDD_XFER_UNIT, %al
	andw	$3, %ax
	movw	%ax, %si
	movb	%bl, FDD_POS(%si)
	popw	%si
	popw	%ax
	cmpb	$0, FDD_XFER_MOVED
	je	9f
	/* Put the frame back where the caller expects it. */
	cli
	movw	FDD_FRAME_SAVE + 24, %ax
	movw	%ax, %ss
	movw	FDD_FRAME_SAVE + 26, %sp
	sti
	movw	%ss, %ax
	movw	%ax, %es
	movw	%sp, %di
	xorw	%ax, %ax
	movw	%ax, %ds
	movw	$FDD_FRAME_SAVE, %si
	movw	$12, %cx
	cld
	rep	movsw
	movb	$0, FDD_XFER_MOVED
9:
	cmpb	$0, FDD_XFER_ERR
	je	fdd_int1b_success
	cmpb	$0, FDD_XFER_NR
	jne	fdd_int1b_not_ready
	jmp	fdd_int1b_io_error


fdd_write_impl:
	movb	-2(%bp), %al
	call	fdd_initialize
	jc	fdd_int1b_not_ready

	/* ES:BP is the public buffer; BX is its byte count. */
	movw	0(%bp), %di
	movw	-4(%bp), %si
	movb	-5(%bp), %bh		/* original CH: sector-size code N */
	movb	-6(%bp), %bl		/* original CL: cylinder */
	movw	-8(%bp), %dx		/* original DH=head, DL=sector */
	movb	-2(%bp), %al
	movb	%al, FDD_XFER_UNIT
	movb	-1(%bp), %al		/* original AH: public SEEK bit */
	andb	$0x10, %al
	movb	%al, FDD_XFER_SEEK
	call	fdd_size_select
	jc	fdd_int1b_bad_parameter

	movb	$0, FDD_XFER_MOVED
	movb	$0, FDD_XFER_ERR

	/*
	 * PC-88 ports copy a whole track to 0x600 while their
	 * stack sits at 0x700, so the destination overlaps the caller's stack.
	 * The NEC BIOS works from its own stack; do the same here, because a
	 * push inside the data phase would otherwise be overwritten by the
	 * sector data (and the IRET frame with it).
	 */
	pushw	%ax
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%di
	pushw	%es
	xorl	%eax, %eax
	movw	%es, %ax
	shll	$4, %eax
	movzwl	%di, %ecx
	addl	%ecx, %eax		/* EAX = buffer start */
	movzwl	%si, %ecx
	addl	%eax, %ecx		/* ECX = buffer end */
	xorl	%edx, %edx
	movw	%ss, %dx
	shll	$4, %edx
	movzwl	%sp, %ebx
	addl	%ebx, %edx		/* EDX = stack top */
	leal	-0x40(%edx), %ebx
	cmpl	%edx, %eax
	jae	1f			/* buffer above the stack */
	cmpl	%ebx, %ecx
	jbe	1f			/* buffer below the stack */

	/* Overlap: copy the 12-word interrupt frame to a scratch area. */
	movw	%sp, %si
	addw	$0x0e, %si		/* frame begins above our 7 pushes */
	movw	%ss, %ax
	movw	%ax, %ds
	xorw	%ax, %ax
	movw	%ax, %es
	movw	$FDD_FRAME_SAVE, %di
	movw	$12, %cx
	rep	movsw
	xorw	%ax, %ax
	movw	%ax, %ds
	movw	%ss, FDD_FRAME_SAVE + 24	/* old SS */
	movw	%sp, %ax
	addw	$0x0e, %ax
	movw	%ax, FDD_FRAME_SAVE + 26	/* old SP */

	/* Prefer a stack directly above the buffer. */
	movzwl	FDD_FRAME_SAVE, %eax		/* buffer segment */
	shll	$4, %eax
	movzwl	FDD_FRAME_SAVE + 16, %ecx	/* buffer offset */
	addl	%ecx, %eax
	movzwl	FDD_FRAME_SAVE + 12, %ecx	/* byte count */
	addl	%ecx, %eax
	addl	$15, %eax
	andl	$-16, %eax
	cmpl	$0x9ef00, %eax
	jbe	2f
	/* No room above: place the stack below the buffer instead. */
	movzwl	FDD_FRAME_SAVE, %eax
	shll	$4, %eax
	movzwl	FDD_FRAME_SAVE + 16, %ecx
	addl	%ecx, %eax
	andl	$-16, %eax
	subl	$0x100, %eax
	cmpl	$0x800, %eax
	jb	3f
2:
	shrl	$4, %eax
	cli
	movw	%ax, %ss
	movw	$0x0100, %sp
	sti
	movb	$1, FDD_XFER_MOVED
	/* Reload the transfer registers from the saved frame. */
	movw	FDD_FRAME_SAVE, %ax
	movw	%ax, %es
	movw	FDD_FRAME_SAVE + 12, %si	/* byte count */
	movw	FDD_FRAME_SAVE + 10, %bx	/* CL=C, CH=N */
	movw	FDD_FRAME_SAVE + 8, %dx		/* DH=H, DL=R */
	movw	FDD_FRAME_SAVE + 16, %di	/* buffer offset */
	movb	FDD_FRAME_SAVE + 14, %al	/* public unit */
	movb	%al, FDD_XFER_UNIT
	call	fdd_size_select
	jmp	4f
3:
	/* Relocation impossible: keep the caller's stack. */
	popw	%es
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
	xorw	%ax, %ax
	movw	%ax, %ds
	jmp	4f
1:
	popw	%es
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ax
4:
	/*
	 * NEC drives are positional: a transfer runs at the position
	 * left by the last seek (or by the previous transfer), and
	 * its C byte only selects the sector ID to match.  Callers
	 * with the SEEK bit position the drive by C, as before;
	 * callers without it (PC-88 derived loaders) are issued at
	 * the recorded position instead.  The issued head is
	 * DH XOR AL bit 2 (NEC fdd_operate).
	 */
	pushw	%ax
	pushw	%si
	testb	$0x10, FDD_XFER_SEEK
	jnz	1f
	movb	FDD_XFER_UNIT, %al
	andw	$3, %ax
	movw	%ax, %si
	movb	FDD_POS(%si), %bl	/* issue cylinder = position */
1:
	movb	FDD_XFER_UNIT, %al
	andb	$4, %al
	shrb	$2, %al
	xorb	%al, %dh		/* effective head */
	popw	%si
	popw	%ax
40:
	testb	$0x10, FDD_XFER_SEEK
	jz	5f
	movb	FDD_XFER_UNIT, %al
	call	fdd_seek_track
	jc	7f
5:
	testw	%si, %si
	jz	6f
	movb	FDD_XFER_UNIT, %al
	call	fdd_write_one
	jc	7f
	cmpw	%cx, %si
	jbe	6f
	subw	%cx, %si

	/* Advance CHS according to the selected physical format. */
	incb	%dl
	cmpb	%ah, %dl
	jbe	40b
	movb	$1, %dl
	xorb	$1, %dh
	testb	%dh, %dh
	jnz	40b
	incb	%bl
	jmp	40b
6:
	jmp	8f
7:
	movb	$1, FDD_XFER_ERR
8:
	/* The transfer leaves the drive at the last cylinder used. */
	pushw	%ax
	pushw	%si
	movb	FDD_XFER_UNIT, %al
	andw	$3, %ax
	movw	%ax, %si
	movb	%bl, FDD_POS(%si)
	popw	%si
	popw	%ax
	cmpb	$0, FDD_XFER_MOVED
	je	9f
	/* Put the frame back where the caller expects it. */
	cli
	movw	FDD_FRAME_SAVE + 24, %ax
	movw	%ax, %ss
	movw	FDD_FRAME_SAVE + 26, %sp
	sti
	movw	%ss, %ax
	movw	%ax, %es
	movw	%sp, %di
	xorw	%ax, %ax
	movw	%ax, %ds
	movw	$FDD_FRAME_SAVE, %si
	movw	$12, %cx
	cld
	rep	movsw
	movb	$0, FDD_XFER_MOVED
9:
	cmpb	$0, FDD_XFER_ERR
	jne	fdd_int1b_io_error
	jmp	fdd_int1b_success



/*
 * Discard a result phase left behind by an earlier command.  Some loaders
 * issue INT 1Bh INIT immediately after a transfer whose result was not fully
 * drained, and a uPD765A rejects every command byte until the pending status
 * bytes are read.  Only the result phase (RQM|DIO without NONDMA) is drained
 * so sector data is never consumed.
 */
fdd_drain_results:
	pushw	%ax
	pushw	%cx
	pushw	%dx
	movw	$0x0010, %cx
	movw	$FDC_MSR, %dx
1:
	inb	%dx, %al
	andb	$0xe0, %al
	cmpb	$0xc0, %al
	jne	2f
	movw	$FDC_FIFO, %dx
	inb	%dx, %al
	movw	$FDC_MSR, %dx
	loop	1b
2:
	popw	%dx
	popw	%cx
	popw	%ax
	ret

	/* CPU reset while the main bank is already selected. */
/*
 * INT 18h AH=14h: read a character-generator pattern.
 *
 * DX holds the character code and BX:CX points at a caller buffer.
 * The buffer receives a size word (0102h for the 8x16 forms, 0202h
 * for 16x16) followed by the pattern, row-interleaved for the 16x16
 * form; the size word is also returned in AX.  DH=80h reads an 8x16
 * ANK glyph, DH=29h-2Bh reads the left half of a 16x16 glyph, and
 * any other DH reads a full 16x16 glyph.  (DH=00h, the 8x8 ANK form,
 * is not reachable through the CG window and stays unimplemented.)
 * Patterns are fetched through the CG window ports (A1h/A3h code,
 * A5h line, A9h data); the line register's bit 5 selects the left
 * (set) or right (clear) half of a 16-dot glyph.
 */
int18_font_read:
	pushw	%ds
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%di
	movw	%bx, %ds		/* buffer segment */
	movw	%dx, %bx		/* BX = character code */
	cmpb	$0x80, %bh
	je	font_read_ank
	cmpb	$0x29, %bh
	jb	1f
	cmpb	$0x2b, %bh
	jbe	font_read_half
1:	/* latch the two-byte code: A1h = DL, A3h = DH - 20h */
	movw	$0xa1, %dx
	movb	%bl, %al
	outb	%al, %dx
	movw	$0xa3, %dx
	movb	%bh, %al
	subb	$0x20, %al
	outb	%al, %dx
	movw	%cx, %di
	movw	$0x0202, (%di)		/* size word: 16x16 */
	addw	$2, %di
	xorb	%cl, %cl
2:	movb	%cl, %al
	orb	$0x20, %al		/* left half */
	movw	$0xa5, %dx
	outb	%al, %dx
	movw	$0xa9, %dx
	inb	%dx, %al
	movb	%al, (%di)
	incw	%di
	movb	%cl, %al		/* right half */
	movw	$0xa5, %dx
	outb	%al, %dx
	movw	$0xa9, %dx
	inb	%dx, %al
	movb	%al, (%di)
	incw	%di
	incb	%cl
	cmpb	$16, %cl
	jb	2b
	movw	$0x0202, %ax
	jmp	font_read_done
font_read_half:
	movw	$0xa1, %dx
	movb	%bl, %al
	outb	%al, %dx
	movw	$0xa3, %dx
	movb	%bh, %al
	subb	$0x20, %al
	outb	%al, %dx
	movw	%cx, %di
	movw	$0x0102, (%di)		/* size word: 8x16 */
	addw	$2, %di
	xorb	%cl, %cl
3:	movb	%cl, %al
	orb	$0x20, %al		/* left half only */
	movw	$0xa5, %dx
	outb	%al, %dx
	movw	$0xa9, %dx
	inb	%dx, %al
	movb	%al, (%di)
	incw	%di
	incb	%cl
	cmpb	$16, %cl
	jb	3b
	movw	$0x0102, %ax
	jmp	font_read_done
font_read_ank:
	movw	$0xa1, %dx
	xorb	%al, %al
	outb	%al, %dx
	movw	$0xa3, %dx
	movb	%bl, %al
	outb	%al, %dx
	movw	%cx, %di
	movw	$0x0102, (%di)		/* size word: 8x16 */
	addw	$2, %di
	xorb	%cl, %cl
4:	movb	%cl, %al
	movw	$0xa5, %dx
	outb	%al, %dx
	movw	$0xa9, %dx
	inb	%dx, %al
	movb	%al, (%di)
	incw	%di
	incb	%cl
	cmpb	$16, %cl
	jb	4b
	movw	$0x0102, %ax
font_read_done:
	popw	%di
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ds
	jmp	int18_return

/*
 * INT 18h AH=1Ah: register a user-defined character (gaiji).
 *
 * DX holds the JIS code and BX:CX points at a caller buffer holding
 * a size word followed by a 32-byte row-interleaved 16x16 pattern.
 * Only the gaiji rows 76h/77h are writable; any other code is
 * ignored, matching the hardware CG window, which only accepts
 * writes in that range.  The pattern is stored through the CG
 * window ports, left half (line bit 5 set) then right half.
 */
int18_gaiji_register:
	pushw	%ax
	movb	%dh, %al
	andb	$0x7e, %al
	cmpb	$0x76, %al
	popw	%ax
	jne	int18_return
	pushw	%ds
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	movw	%bx, %ds		/* buffer segment */
	movw	%dx, %bx		/* BX = character code */
	movw	%cx, %si
	addw	$2, %si			/* pattern follows the size word */
	movw	$0xa1, %dx
	movb	%bl, %al
	outb	%al, %dx
	movw	$0xa3, %dx
	movb	%bh, %al
	subb	$0x20, %al
	outb	%al, %dx
	xorb	%cl, %cl
1:	movb	%cl, %al
	orb	$0x20, %al		/* left half */
	movw	$0xa5, %dx
	outb	%al, %dx
	movb	(%si), %al
	incw	%si
	movw	$0xa9, %dx
	outb	%al, %dx
	movb	%cl, %al		/* right half */
	movw	$0xa5, %dx
	outb	%al, %dx
	movb	(%si), %al
	incw	%si
	movw	$0xa9, %dx
	outb	%al, %dx
	incb	%cl
	cmpb	$16, %cl
	jb	1b
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	popw	%ds
	jmp	int18_return

/*
 * INT 1Bh AH=0Eh: set the floppy density/surface mode.
 *
 * NEC firmware keeps one mode byte per interface family: 0493h
 * for the 1-MiB classes (10h/30h/40h/90h) and 05CAh for the
 * 640-KiB classes (00h/20h/50h/70h); POST seeds both with 0FFh.
 * With AH bit 7 set, the byte's high nibble (density) takes
 * AH's low nibble; with it clear, the low nibble (surface)
 * does.  The transfer path derives the medium geometry from
 * the image itself, so the byte is bookkeeping, but early
 * loaders issue this call before their
 * transfers and must not be handed a bad-command error.
 *
 * Frame: -2(%bp) holds the caller's AL, -1(%bp) the caller's AH.
 */
fdd_int1b_mode_set:
	movb	-2(%bp), %al		/* caller device class */
	andb	$0xf0, %al
	movw	$FDD_MODE_2DD, %si
	cmpb	$0x10, %al
	je	1f
	cmpb	$0x30, %al
	je	1f
	cmpb	$0x40, %al
	je	1f
	cmpb	$0x90, %al
	jne	2f
1:
	movw	$FDD_MODE_2HD, %si
2:
	movb	-1(%bp), %al		/* caller AH */
	testb	$0x80, %al
	jnz	3f
	andb	$0x0f, %al		/* surface: low nibble */
	movb	%al, %ah
	movb	(%si), %al
	andb	$0xf0, %al
	orb	%ah, %al
	movb	%al, (%si)
	jmp	fdd_int1b_success
3:
	andb	$0x0f, %al		/* density: high nibble */
	shlb	$4, %al
	movb	%al, %ah
	movb	(%si), %al
	andb	$0x0f, %al
	orb	%ah, %al
	movb	%al, (%si)
	jmp	fdd_int1b_success

/*
 * PC-9821 INT 1Bh support island.  The main BIOS body that starts
 * at FD80_FILE_BASE ends at the fixed-address tables and has no
 * room left, so the machine-type probe and the genuine dispatch
 * live here, in the free tail of the fixed-address region.  They
 * are reached only by call/jmp from the dispatcher, never by
 * fall-through.
 */
	.org	0x17790

/*
 * Probe for the PCI host bridge, using configuration mechanism #1
 * exactly as select_ide_rom does: the host-bridge config read
 * returns all ones when the bridge is absent.  The fork's machine
 * types map one-to-one onto that answer (pc9801 has no PCI bus;
 * pc9821 always has one), making this the runtime machine-type
 * test wherever the two firmwares diverge.  Returns with ZF set
 * when the bridge is absent (pc9801) and clear when it is present
 * (pc9821).  Every register is preserved; the pops do not disturb
 * the flags left by the compare.
 */
pci_present:
	pushl	%eax
	pushw	%dx
	movl	$0x80000000, %eax
	movw	$PCI_CONF_ADDR, %dx
	outl	%eax, %dx
	movw	$PCI_CONF_DATA, %dx
	inl	%dx, %eax
	cmpl	$0xffffffff, %eax
	popw	%dx
	popl	%eax
	ret

/*
 * PC-9821 INT 1Bh dispatch: the genuine NEC two-stage scheme.
 *
 * Stage 1 consults the registration table at 0000:04B0h, indexed
 * by device class (AL >> 4).  A nonzero byte is the high byte of
 * the segment of the disk ROM that claimed the class at POST (the
 * IDE ROM claims classes 0 and 8; the SCSI ROM claims classes 2,
 * 0Ah and 0Ch).  The call is forwarded to that ROM's entry at
 * offset 18h through the 04ACh dispatch cell, under the standard
 * saved-register frame (int1b_rom_frame).  AH plays no part in
 * the routing.
 *
 * Stage 2 serves unclaimed classes from the built-in handler,
 * decoding AL alone, as the NEC firmware does.  The classes the
 * fork's floppy handler implements (10h/30h/70h/90h) are served
 * by it; every other unclaimed class is rejected with AH=40h and
 * CF set.  That includes class 00h for every AH when no disk ROM
 * claimed it: the DOS boot chain is unaffected, because the IDE
 * ROM claims class 0 at POST and stage 1 delivers its calls.
 */
int1b_genuine:
	pushw	%bp
	movw	%sp, %bp
	pushw	%ax			/* BP-2: caller's AX */
	pushw	%ds			/* BP-4 */
	pushw	%bx			/* BP-6 */
	xorw	%bx, %bx
	movw	%bx, %ds		/* DS = 0: the BIOS work area */
	movb	-2(%bp), %bl	/* caller's AL */
	shrb	$4, %bl			/* BL = device class */
	movb	0x04b0(%bx), %bl	/* BL = owning ROM segment high byte */
	testb	%bl, %bl
	jnz	int1b_genuine_rom
	/* Unclaimed class: built-in decode on AL alone. */
	movb	-2(%bp), %al
	andb	$0xf0, %al
	cmpb	$0x10, %al
	je	int1b_genuine_fdd
	cmpb	$0x30, %al
	je	int1b_genuine_fdd
	cmpb	$0x70, %al
	je	int1b_genuine_fdd
	cmpb	$0x90, %al
	je	int1b_genuine_fdd
	/* Reject like the genuine built-in handler: AH=40h, CF set. */
	movb	$0x40, -1(%bp)
	orw	$0x0001, 6(%bp)
	popw	%bx
	popw	%ds
	popw	%ax
	popw	%bp
	iret
int1b_genuine_fdd:
	popw	%bx
	popw	%ds
	popw	%ax
	popw	%bp
	jmp	fdd_int1b
int1b_genuine_rom:
	movw	$0x0018, 0x04ac
	movb	$0x00, 0x04ae
	movb	%bl, 0x04af
	popw	%bx
	popw	%ds
	popw	%ax
	popw	%bp
	jmp	int1b_rom_frame

/*
 * Build the standard saved-register frame the disk option ROMs
 * expect (AX at BP+0, BX at BP+2, CX at BP+4, DX at BP+6, BP at
 * BP+8, ES at BP+10, DI at BP+12, SI at BP+14, DS at BP+16; see
 * int1b_entry in ide.S) and far-call the ROM whose entry the
 * 04ACh dispatch cell publishes.  The D8000 window is banked, so
 * select the IDE bank first when the target segment is D800h;
 * permanently mapped ROM segments (the C-Bus SCSI ROM at D2000h)
 * need no selection.
 */
int1b_rom_frame:
	pushw	%ds
	pushw	%si
	pushw	%di
	pushw	%es
	pushw	%bp
	pushw	%dx
	pushw	%cx
	pushw	%bx
	pushw	%ax
	movw	%sp, %bp
	xorw	%bx, %bx
	movw	%bx, %ds
	cmpw	$0xd800, 0x04ae
	jne	int1b_rom_frame_jump
	call	select_ide_rom
int1b_rom_frame_jump:
	ljmp	*0x04ac

/*
 * PC-9801 legacy dispatch helper: publish the fixed-disk service
 * segment in the 04ACh dispatch cell.  The IDE ROM segment D800h
 * is the default, exactly as the legacy dispatcher has always
 * published it.  For classes 0 and 8 only, the POST registration
 * table at 0000:04B0h is also consulted: when a different option
 * ROM claimed the class there (a SASI board at D000h, say), that
 * owner's segment is published instead, so the ROM that claimed
 * a fixed-disk class at POST is the one that serves it at
 * runtime.  Any other class, an unclaimed class, and a class the
 * IDE ROM owns all keep the D800h default, byte for byte.
 * Entered with DS=0000h and AL holding the caller's device code;
 * every register is preserved.
 */
int1b_legacy_target:
	pushw	%ax
	pushw	%bx
	movw	$0xd800, 0x04ae		/* default: the IDE ROM */
	xorw	%bx, %bx
	movb	%al, %bl
	shrb	$4, %bl			/* BL = device class */
	cmpb	$0x00, %bl
	je	1f
	cmpb	$0x08, %bl
	jne	2f
1:
	movb	0x04b0(%bx), %al	/* AL = owning ROM segment high byte */
	cmpb	$0xd8, %al
	je	2f			/* the IDE ROM owns it: keep the default */
	testb	%al, %al
	jz	2f			/* unclaimed: keep the default */
	movb	$0x00, 0x04ae
	movb	%al, 0x04af
2:
	popw	%bx
	popw	%ax
	ret

/*
 * INT 18h AH=30h: set the CRT mode (the PC-9821 31-kHz / 256-colour
 * extension), islanded with the other late BIOS services because the
 * main body has no room left.  AL selects the horizontal rate (the
 * value must be 08h-0Fh; bit 2 selects 31 kHz) and BH the screen
 * (bits 5:4 select the 200/400/480-line class, bits 1:0 the screen
 * variant).  A valid request reprograms both GDCs from the timing
 * tables below, switches the analogue 256-colour flip-flops for the
 * 480-line class, updates the CRT work-area bytes (053Ch, 054Dh,
 * 0597h), and returns AH=05h with AL=BH=00h.  An invalid request
 * changes nothing and returns AH=00h with AL=BH=01h; software that
 * probes for the extension's presence with AL=BH=00h depends on
 * that answer, so the function must not be a silent no-op.
 *
 * The tables and the selection arithmetic reproduce the NEC
 * firmware's behaviour: the master/slave SYNC streams, the cursor
 * raster and the CRTC values are the ones the genuine BIOS
 * programs for each class.
 */
	.org	0x17860

int18_crt_mode_set:
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%si
	pushw	%di
	movb	%al, %cl		/* CL = rate */
	movb	%bh, %ch		/* CH = screen */
	movb	%cl, %al
	andb	$0xf8, %al
	cmpb	$0x08, %al
	jne	crt30_invalid
	movb	%ch, %al
	andb	$0xcc, %al
	jnz	crt30_invalid
	movb	%ch, %al
	andb	$0x03, %al
	cmpb	$0x03, %al
	je	crt30_invalid
	movb	%ch, %al
	andb	$0x30, %al
	cmpb	$0x30, %al
	je	crt30_480
	/* The 200/400-line classes reject screen variants 2 and 3. */
	movb	%ch, %al
	andb	$0x03, %al
	cmpb	$0x02, %al
	jae	crt30_invalid
	/* Timing base by rate: 15 kHz default, 24 kHz, or 31 kHz. */
	xorb	%dl, %dl		/* DL = CRT data index base */
	xorb	%dh, %dh		/* DH = master SYNC index */
	xorb	%bl, %bl		/* BL = slave SYNC index */
	testb	$0x04, %cl
	jz	1f
	movb	$2, %dl
	movb	$2, %dh
	movb	$4, %bl
	jmp	2f
1:
	testb	$0x40, CRT_GRAPH_MODE
	jz	2f
	movb	$2, %dl
	movb	$1, %dh
	movb	$2, %bl
2:
	/*
	 * A split-screen request (BH bit 5) on a machine already
	 * running the 80-word slave pitch keeps the alternate slave
	 * timing; every other sub-480 request leaves 256-colour mode.
	 */
	testb	$0x20, %ch
	jz	3f
	testb	$0x04, CRT_GRAPH_MODE + 1
	jz	3f
	incb	%bl
	xorb	%ah, %ah		/* AH bit 0: not the 480 class */
	jmp	crt30_apply
3:
	call	crt30_analog_off
	xorb	%ah, %ah
	jmp	crt30_apply
crt30_480:
	testb	$0x0c, %cl
	jz	crt30_invalid
	movb	$4, %dl
	movb	$3, %dh
	movb	$1, %bl
	call	crt30_analog_on
	movb	$1, %ah			/* AH bit 0: the 480 class */
crt30_apply:
	/* Add the screen variant to the CRT data index (and, for the
	 * 480 class, to the master SYNC index as well). */
	movb	%ch, %al
	andb	$0x03, %al
	addb	%al, %dl
	testb	$1, %ah
	jz	1f
	addb	%al, %dh
1:
	/* Horizontal rate select: 31 kHz when rate bit 2 is set. */
	xorb	%al, %al
	testb	$0x04, %cl
	jz	1f
	movb	$1, %al
1:
	pushw	%dx
	movw	$0x09a8, %dx
	outb	%al, %dx
	popw	%dx
	/* Publish the screen class in CRT_BIOS bits 1:0. */
	movb	%ch, %al
	shrb	$4, %al
	andb	$0x03, %al
	andb	$0xfc, 0x0597
	orb	%al, 0x0597
	/* CRT status flag: bit 0 = first screen, bit 4 = second. */
	andb	$0xee, CRT_MODE
	testb	$0x01, %ch
	jnz	1f
	orb	$0x01, CRT_MODE
1:
	testb	$0x02, %ch
	jz	1f
	orb	$0x10, CRT_MODE
1:
	/* PRXDUPD bit 2 records the 80-word slave pitch selection. */
	testb	$0x01, %bl
	jz	1f
	orb	$0x04, CRT_GRAPH_MODE + 1
	jmp	2f
1:
	andb	$0xfb, CRT_GRAPH_MODE + 1
2:
	/*
	 * Pack the remaining screen-derived choices into AH: bit 1 =
	 * the slave SCROLL start is the split screen at word 8000
	 * (BH bits 5:4 == 01b); bit 2 = the mode-1 graphic bit and
	 * the slave CSRFORM take their set values (only when BH bit 5
	 * is clear on a 24-kHz CRT).
	 */
	andb	$0x01, %ah
	movb	%ch, %al
	andb	$0x30, %al
	cmpb	$0x10, %al
	jne	1f
	orb	$0x02, %ah
1:
	testb	$0x20, %ch
	jnz	1f
	testb	$0x40, CRT_GRAPH_MODE
	jz	1f
	orb	$0x04, %ah
1:
	/* The slave clock flip-flops follow the slave timing parity. */
	testb	$0x01, %bl
	jz	1f
	movb	$0x85, %al
	outb	%al, $GDC_MODE_2
	movb	$0x87, %al
	outb	%al, $GDC_MODE_2
	jmp	2f
1:
	movb	$0x84, %al
	outb	%al, $GDC_MODE_2
	movb	$0x86, %al
	outb	%al, $GDC_MODE_2
2:
	pushw	%ax			/* preserve the packed choices */
	/* Master (text) GDC: SYNC from the master table. */
	movb	$0x0e, %al		/* SYNC */
	outb	%al, $GDC_TEXT_CMD
	movw	$(crt30_master_sync - FD80_FILE_BASE), %si
	movzbw	%dh, %ax
	shlw	$3, %ax
	addw	%ax, %si
	movw	$8, %cx
1:
	movb	%cs:(%si), %al
	outb	%al, $GDC_TEXT_PARAM
	incw	%si
	loop	1b
	/* Master SCROLL: zeroed. */
	movb	$0x70, %al		/* SCROLL */
	outb	%al, $GDC_TEXT_CMD
	xorb	%al, %al
	outb	%al, $GDC_TEXT_PARAM
	outb	%al, $GDC_TEXT_PARAM
	outb	%al, $GDC_TEXT_PARAM
	outb	%al, $GDC_TEXT_PARAM
	/* Master PITCH: 80 words. */
	movb	$0x47, %al		/* PITCH */
	outb	%al, $GDC_TEXT_CMD
	movb	$80, %al
	outb	%al, $GDC_TEXT_PARAM
	/* Master CSRFORM from the CRT data table. */
	movw	$(crt30_data - FD80_FILE_BASE), %si
	movzbw	%dl, %ax
	shlw	$2, %ax
	addw	%ax, %si
	movb	$0x4b, %al		/* CSRFORM */
	outb	%al, $GDC_TEXT_CMD
	movb	%cs:(%si), %al		/* raster */
	outb	%al, $GDC_TEXT_PARAM
	xorb	%al, %al
	outb	%al, $GDC_TEXT_PARAM
	movb	%cs:(%si), %al
	shlb	$3, %al
	addb	$3, %al
	outb	%al, $GDC_TEXT_PARAM
	/* CRTC registers from the same table row. */
	pushw	%dx
	movw	$0x0070, %dx
	movb	%cs:1(%si), %al		/* pl */
	outb	%al, %dx
	movw	$0x0072, %dx
	movb	%cs:2(%si), %al		/* bl */
	outb	%al, %dx
	movw	$0x0074, %dx
	movb	%cs:3(%si), %al		/* cl */
	outb	%al, %dx
	movw	$0x0076, %dx
	xorb	%al, %al		/* ssl */
	outb	%al, %dx
	movw	$0x0078, %dx
	movb	$1, %al			/* sur */
	outb	%al, %dx
	movw	$0x007a, %dx
	xorb	%al, %al		/* sdr */
	outb	%al, %dx
	popw	%dx
	popw	%ax			/* restore the packed choices */
	/* Slave (graphics) GDC: SYNC from the slave table. */
	pushw	%ax
	movb	$0x0e, %al		/* SYNC */
	outb	%al, $GDC_GRAPH_CMD
	movw	$(crt30_slave_sync - FD80_FILE_BASE), %si
	movzbw	%bl, %ax
	shlw	$3, %ax
	addw	%ax, %si
	movw	$8, %cx
1:
	movb	%cs:(%si), %al
	outb	%al, $GDC_GRAPH_PARAM
	incw	%si
	loop	1b
	popw	%ax
	/* Slave SCROLL: start word and the pitch attribute bit. */
	movb	$0x70, %al		/* SCROLL */
	outb	%al, $GDC_GRAPH_CMD
	xorb	%al, %al
	testb	$0x02, %ah
	jz	1f
	movb	$0x40, %al
1:
	outb	%al, $GDC_GRAPH_PARAM
	xorb	%al, %al
	testb	$0x02, %ah
	jz	1f
	movb	$0x1f, %al
1:
	outb	%al, $GDC_GRAPH_PARAM
	xorb	%al, %al
	outb	%al, $GDC_GRAPH_PARAM
	xorb	%al, %al
	testb	$0x01, %bl
	jz	1f
	movb	$0x40, %al
1:
	outb	%al, $GDC_GRAPH_PARAM
	/* Slave PITCH: 80 words on the odd timings, else 40. */
	movb	$0x47, %al		/* PITCH */
	outb	%al, $GDC_GRAPH_CMD
	movb	$40, %al
	testb	$0x01, %bl
	jz	1f
	movb	$80, %al
1:
	outb	%al, $GDC_GRAPH_PARAM
	/* Slave CSRFORM and the mode-1 graphic bit. */
	movb	$0x4b, %al		/* CSRFORM */
	outb	%al, $GDC_GRAPH_CMD
	xorb	%al, %al
	testb	$0x04, %ah
	jz	1f
	movb	$1, %al
1:
	outb	%al, $GDC_GRAPH_PARAM
	movb	$0x08, %al		/* mode-1 register 4 */
	testb	$0x04, %ah
	jz	1f
	movb	$0x09, %al
1:
	outb	%al, $GDC_MODE_1
	/* Success: AH=05h, AL=00h, BH=00h. */
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	movw	$0x0500, %ax
	xorb	%bh, %bh
	jmp	int18_return
crt30_invalid:
	popw	%di
	popw	%si
	popw	%dx
	popw	%cx
	popw	%bx
	movw	$0x0001, %ax		/* AH=00h, AL=01h */
	movb	$0x01, %bh
	jmp	int18_return

	/*
	 * PC-9821 256-colour mode control: CH=1 engages the analogue
	 * 256-colour extension, CH=0 releases it.  The genuine handler
	 * gates on a POST-maintained flag and on the CRT BIOS work area
	 * reporting the 400-line screen class; the presence test used
	 * here is the port 9A0h selector-0Ah readback (see pegc_probe),
	 * and the flip-flop sequences are the ones crt30_analog_on/off
	 * already perform for INT 18h AH=30h.  No register is changed
	 * and no return value is produced.  For CH=0 the work byte is
	 * reduced to its bit 7 plus bit 2, as the genuine handler does;
	 * for any other CH only bit 2 is set.
	 */
int18_pegc_mode:
	pushw	%ax
	pushw	%dx
	movb	0x0597, %al
	andb	$0x03, %al
	cmpb	$0x02, %al
	jne	1f
	movw	$GDC_MODE_STATUS, %dx
	movb	$0x0a, %al		/* PEGC mode-presence selector */
	outb	%al, %dx
	inb	%dx, %al
	testb	$0x01, %al
	jz	1f
	cmpb	$0, %ch
	je	2f
	cmpb	$1, %ch
	je	3f
	orb	$0x04, CRT_GRAPH_MODE + 1
	jmp	1f
2:
	movb	CRT_GRAPH_MODE + 1, %al
	andb	$0x80, %al
	pushw	%ax
	call	crt30_analog_off
	andb	$0x80, CRT_GRAPH_MODE + 1
	popw	%ax
	orb	%al, CRT_GRAPH_MODE + 1
	orb	$0x04, CRT_GRAPH_MODE + 1
	jmp	1f
3:
	call	crt30_analog_on
1:
	popw	%dx
	popw	%ax
	jmp	int18_return

crt30_analog_on:
	movb	$0x07, %al		/* unlock extended mode writes */
	outb	%al, $GDC_MODE_2
	movb	$0x21, %al		/* enable packed 256-colour mode */
	outb	%al, $GDC_MODE_2
	movb	$0x69, %al		/* enable the 256-colour extension */
	outb	%al, $GDC_MODE_2
	movb	$0x06, %al		/* protect extended mode writes */
	outb	%al, $GDC_MODE_2
	orb	$0x80, CRT_GRAPH_MODE + 1
	ret
crt30_analog_off:
	movb	$0x07, %al		/* unlock extended mode writes */
	outb	%al, $GDC_MODE_2
	movb	$0x20, %al		/* disable packed 256-colour mode */
	outb	%al, $GDC_MODE_2
	movb	$0x68, %al		/* disable the 256-colour extension */
	outb	%al, $GDC_MODE_2
	movb	$0x06, %al		/* protect extended mode writes */
	outb	%al, $GDC_MODE_2
	andb	$0x7f, CRT_GRAPH_MODE + 1
	ret

crt30_master_sync:
	.byte	0x10, 0x4e, 0x07, 0x25, 0x0d, 0x0f, 0xc8, 0x94	/* 15 kHz */
	.byte	0x10, 0x4e, 0x07, 0x25, 0x07, 0x07, 0x90, 0x65	/* 24 kHz */
	.byte	0x10, 0x4e, 0x47, 0x0c, 0x07, 0x0d, 0x90, 0x89	/* 31 kHz */
	.byte	0x10, 0x4e, 0x4b, 0x0c, 0x03, 0x06, 0xe0, 0x95	/* 480, 20 rows */
	.byte	0x10, 0x4e, 0x4b, 0x0c, 0x03, 0x0b, 0xdb, 0x95	/* 480, 25 rows */
	.byte	0x10, 0x4e, 0x4b, 0x0c, 0x03, 0x06, 0xe0, 0x95	/* 480, 30 rows */
crt30_slave_sync:
	.byte	0x02, 0x26, 0x03, 0x11, 0x86, 0x0f, 0xc8, 0x94	/* 15 kHz, low */
	.byte	0x02, 0x4e, 0x4b, 0x0c, 0x83, 0x06, 0xe0, 0x95	/* 31 kHz, high */
	.byte	0x02, 0x26, 0x03, 0x11, 0x83, 0x07, 0x90, 0x65	/* 24 kHz, low */
	.byte	0x02, 0x4e, 0x07, 0x25, 0x87, 0x07, 0x90, 0x65	/* 24 kHz, mid */
	.byte	0x02, 0x26, 0x41, 0x0c, 0x83, 0x0d, 0x90, 0x89	/* 31 kHz, low */
	.byte	0x02, 0x4e, 0x47, 0x0c, 0x87, 0x0d, 0x90, 0x89	/* 31 kHz, mid */
crt30_data:
	.byte	0x09, 0x1f, 0x08, 0x08	/* raster, pl, bl, cl: 200 lines, 20 rows */
	.byte	0x07, 0x00, 0x07, 0x08	/* 200 lines, 25 rows */
	.byte	0x13, 0x1e, 0x11, 0x10	/* 400 lines, 20 rows */
	.byte	0x0f, 0x00, 0x0f, 0x10	/* 400 lines, 25 rows */
	.byte	0x17, 0x1c, 0x13, 0x10	/* 480 lines, 20 rows */
	.byte	0x12, 0x1f, 0x11, 0x10	/* 480 lines, 25 rows */
	.byte	0x0f, 0x00, 0x0f, 0x10	/* 480 lines, 30 rows */

/* Select the CRT line mode from DIPSW1-1 for POST and INT 18h/AH=0Ah. */
dipsw_crt_mode:
	pushw	%ax
	inb	$0x33, %al
	testb	$0x08, %al
	jz	1f
	orb	$0x80, CRT_MODE
	movb	$0x0f, CRT_RASTER
	jmp	2f
1:
	andb	$0x7f, CRT_MODE
	movb	$0x07, CRT_RASTER
2:
	popw	%ax
	ret

	.org	0x17ff0
	ljmp	$BIOS_SEG, $0x0000

	.org	0x18000
