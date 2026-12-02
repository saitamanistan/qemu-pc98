/*
 * Free PC-98 SASI option ROM
 * Copyright (C) 2026 Awe Morris
 *
 * This ROM implements the PC-98 common fixed-disk INT 1Bh interface
 * for the SASI hard-disk board (I/O ports 80h/82h, DMA channel 0,
 * IRQ 9) and direct IPL boot from its 256-byte-sector disks.  It is
 * an independent implementation based on the public board interface
 * and the option-ROM ABI used by the free PC-98 BIOS in this tree.
 * No code from NEC's SASI BIOS is included.
 *
 * The install and initialisation entries follow the genuine board's
 * contract; the INT 1Bh service and the boot entry still report
 * not-ready until the transfer service is implemented.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

.code16
.text

	.equ	WA_BUSY,		0x0456
	.equ	WA_DISK_ROM0,		0x04b0
	.equ	WA_DISK_ROM1,		0x04b8
	.equ	WA_SASI_DONE,		0x055f

	.equ	PIC1_CMD,		0x0000
	.equ	PIC2_CMD,		0x0008
	.equ	SASI_OCR,		0x0082

	/*
	 * PC-98 C-Bus disk ROM entry table.  The boot-control property
	 * patches the complete three-byte entry at 15h, so every entry
	 * is independent.
	 */
	.globl	_start
_start:
	lret
	nop
	nop
	lret
	nop
	nop
	lret
	nop
	nop

	.org	0x0009
	.byte	0x55, 0xaa, 0x02
	.byte	0xe9
	.word	install_entry - . - 2
	.byte	0xe9
	.word	init_entry - . - 2
	lret
	nop
	nop
	.byte	0xe9
	.word	boot_entry - . - 2
	.byte	0xe9
	.word	int1b_entry - . - 2
	lret
	nop
	nop
	lret
	nop
	nop
	lret
	nop
	nop
	lret
	nop
	nop
	lret
	nop
	nop
	lret
	nop
	nop
	lret
	nop
	nop
	lret
	nop
	nop

	.org	0x0040

/*
 * Install report and registration.  The main BIOS passes BX pointing
 * at its template byte with DS = 0; the SASI report byte is D9h.
 * Claim the fixed-disk classes 0 and 8 only while they are still
 * unclaimed, the same polite pattern as the IDE ROM: which board owns
 * the classes is decided by the POST call order in the main BIOS.
 */
install_entry:
	movb	$0xd9, 0(%bx)
	cmpb	$0, WA_DISK_ROM0
	jne	1f
	movw	%cs, %ax
	movb	%ah, WA_DISK_ROM0
	movb	%ah, WA_DISK_ROM1
1:	lret

/*
 * Install the IRQ 9 completion handler, then self-issue INT 1Bh
 * INITIALIZE so the service can publish its units, in the genuine
 * board's order.  The unit publication itself belongs to the
 * INITIALIZE service, which is still a not-ready stub here.
 */
init_entry:
	pushw	%ds
	pushw	%ax
	xorw	%ax, %ax
	movw	%ax, %ds
	movw	$sasi_interrupt, 0x0044
	movw	%cs, %ax
	movw	%ax, 0x0046
	movw	$0x0300, %ax		/* INITIALIZE, unit 0 */
	int	$0x1b
	popw	%ax
	popw	%ds
	lret

/* Boot entry: no IPL transfer until the service is implemented. */
boot_entry:
	lret

/*
 * Direct disk-ROM entry.  BP addresses the standard saved-register
 * frame: AX +00, BX +02, CX +04, DX +06, BP +08, ES +0A, DI +0C,
 * SI +0E, DS +10, IP +12, CS +14, FLAGS +16.
 *
 * Stub: every request reports not-ready (AH = 60h) until the
 * transfer service is implemented.
 */
int1b_entry:
	pushl	%eax
	pushl	%ecx
	pushl	%edx
	xorw	%ax, %ax
	movw	%ax, %ds
	incb	WA_BUSY
	movb	$0x60, %ah		/* not ready */
	/* fall through */
int1b_finish:
	movb	%ah, 1(%bp)
	andb	$0xfe, 0x16(%bp)
	cmpb	$0x20, %ah
	jb	1f
	orb	$0x01, 0x16(%bp)
1:	decb	WA_BUSY
	popl	%edx
	popl	%ecx
	popl	%eax
	popw	%ax
	popw	%bx
	popw	%cx
	popw	%dx
	popw	%bp
	popw	%es
	popw	%di
	popw	%si
	popw	%ds
	iret

/*
 * IRQ 9 completion handler.  A finished status phase marks the
 * pending operation complete in the work area ([055Fh] bit 0) and
 * acknowledges the board through the OCR; the EOI order (slave,
 * then the master when the slave has nothing else in service)
 * matches the genuine board.
 */
sasi_interrupt:
	pushw	%ax
	inb	$SASI_OCR, %al
	andb	$0xfd, %al
	cmpb	$0xad, %al
	je	1f
	andb	$0xf9, %al
	cmpb	$0xa1, %al
	jne	2f
1:	pushw	%ds
	xorw	%ax, %ax
	movw	%ax, %ds
	orb	$0x01, WA_SASI_DONE
	movb	$0xc0, %al
	outb	%al, $SASI_OCR
	popw	%ds
2:	movb	$0x20, %al
	outb	%al, $PIC2_CMD
	movb	$0x0b, %al
	outb	%al, $PIC2_CMD
	inb	$PIC2_CMD, %al
	testb	%al, %al
	jne	3f
	movb	$0x20, %al
	outb	%al, $PIC1_CMD
3:	popw	%ax
	iret
