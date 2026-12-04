/*
 * Free PC-98 SASI option ROM
 * Copyright (C) 2026 Awe Morris
 * Copyright (C) 2026 Kazuhiko Hotta
 *
 * This ROM implements the PC-98 common fixed-disk INT 1Bh interface
 * for the SASI hard-disk board (I/O ports 80h/82h, DMA channel 0,
 * IRQ 9) and direct IPL boot from its 256-byte-sector disks.  It is
 * an independent implementation based on the public board interface
 * and the option-ROM ABI used by the free PC-98 BIOS in this tree.
 * No code from NEC's SASI BIOS is included.
 *
 * The install and initialisation entries follow the genuine board's
 * contract.  The INT 1Bh service implements the reference function
 * set (Initialize, Sense, Read, Write, Verify, Format) over the
 * board's bus engine, in programmed-I/O and DMA modes, and the boot
 * entry loads the IPL through it.
 *
 * The ROM image itself is read-only, so service state lives in the
 * BIOS work area at 0560h-0583h, which no other part of this BIOS
 * uses; the genuine map's DISK_RESULT byte at 0564h is left alone.
 * Every service call rebuilds the state it relies on, so the cells
 * only have to survive a single call.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

.code16
.text

	.equ	WA_BUSY,		0x0456
	.equ	WA_DISK_ROM0,		0x04b0
	.equ	WA_DISK_ROM1,		0x04b8
	.equ	WA_BOOT_OFF,		0x04ac
	.equ	WA_BOOT_SEG,		0x04ae
	.equ	WA_DRIVES,		0x055d
	.equ	WA_SASI_DONE,		0x055f
	.equ	WA_BOOT_DEVICE,		0x0584

	/* SASI service work area, 0560h-0583h (see the header note). */
	.equ	WA_SASI_UNIT,		0x0560
	.equ	WA_SASI_OCR,		0x0561
	.equ	WA_SASI_OPCODE,		0x0562
	.equ	WA_SASI_MEDIATYPE,	0x0563
	.equ	WA_SASI_HEADS,		0x0565
	.equ	WA_SASI_SECTORS,	0x0566
	.equ	WA_SASI_CYLINDERS,	0x0567
	.equ	WA_SASI_STATUS,		0x0569
	.equ	WA_SASI_CDB,		0x056a
	.equ	WA_SASI_SENSE,		0x0570
	.equ	WA_SASI_LBA,		0x0574
	.equ	WA_SASI_BUFADDR,	0x0578
	.equ	WA_SASI_BYTES,		0x057c
	.equ	WA_SASI_CHUNK,		0x0580

	.equ	PIC1_CMD,		0x0000
	.equ	PIC2_CMD,		0x0008
	.equ	PIC2_DATA,		0x000a
	.equ	SASI_CMD,		0x0080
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
 * Install the IRQ 9 completion handler and unmask IRQ 9 on the slave
 * PIC (the IDE ROM does the same in its init), then self-issue
 * INT 1Bh INITIALIZE so the service can publish its units, in the
 * genuine board's order.  The unit publication itself belongs to the
 * INITIALIZE service.
 */
init_entry:
	pushw	%ds
	pushw	%ax
	xorw	%ax, %ax
	movw	%ax, %ds
	movw	$sasi_interrupt, 0x0044
	movw	%cs, %ax
	movw	%ax, 0x0046
	inb	$PIC2_DATA, %al
	andb	$0xfd, %al
	outb	%al, $PIC2_DATA
	movw	$0x0300, %ax		/* INITIALIZE, unit 0 */
	int	$0x1b
	popw	%ax
	popw	%ds
	lret

/*
 * Boot entry.  Mirrors the reference SASI BIOS: only the unit
 * selects 0Ah and 0Bh proceed, and only when INITIALIZE published
 * the unit in the fixed-disk bitmap at 055Dh.  The first 1024 bytes
 * (the IPL and its partition sector) are read through this ROM's own
 * INT 1Bh service into 1FC0:0000, the boot device byte at 0584h is
 * set, and control passes to the IPL through the boot vector cells.
 */
boot_entry:
	cmpb	$0x0a, %al
	je	1f
	cmpb	$0x0b, %al
	jne	8f
1:
	subb	$0x0a, %al		/* unit number 0 or 1 */
	pushw	%ds
	pushw	%ax
	xorw	%ax, %ax
	movw	%ax, %ds
	popw	%ax
	movb	%al, WA_SASI_UNIT
	movb	%al, %cl
	movb	$0x01, %al
	shlb	%cl, %al		/* drive bit for the unit */
	testb	%al, WA_DRIVES
	jz	7f
	movw	$0x1fc0, %ax
	movw	%ax, %es
	xorw	%bp, %bp
	movw	$0x0400, %bx		/* 1024 bytes */
	xorw	%cx, %cx
	xorw	%dx, %dx
	movb	WA_SASI_UNIT, %al
	movb	$0x06, %ah		/* READ */
	int	$0x1b
	jc	7f
	movb	WA_SASI_UNIT, %al
	orb	$0x80, %al
	movb	%al, WA_BOOT_DEVICE
	movw	$0x0000, WA_BOOT_OFF
	movw	$0x1fc0, WA_BOOT_SEG
	/* The saved DS stays on the stack across the IPL call, the
	 * same discipline as the SCSI ROM: the indirect call reads
	 * its pointer through DS, which is still 0 here. */
	lcall	*WA_BOOT_OFF
	popw	%ds
	lret				/* the IPL returned */
7:
	popw	%ds
8:
	lret

/*
 * Direct disk-ROM entry.  BP addresses the standard saved-register
 * frame: AX +00, BX +02, CX +04, DX +06, BP +08, ES +0A, DI +0C,
 * SI +0E, DS +10, IP +12, CS +14, FLAGS +16.
 *
 * The function set and result codes mirror the reference SASI BIOS:
 *
 *   AH bit 7 set   CHS addressing (AH = 84h is the geometry sense)
 *   AH bit 6 set   DMA transfer instead of programmed I/O
 *   AH & 0Fh = 0,2,8-C,E   fail with 40h
 *              1           Verify: succeeds, no media access
 *              3           Initialize: publish ready units at 055Dh
 *              4           Sense: media type and geometry
 *              5           Write
 *              6           Read
 *              7           Retract: succeeds
 *              D           Format track
 *              F           succeeds
 *
 * A class other than 0/8, a unit number above 1, and a unit that
 * does not answer Test Unit Ready all fail with 60h (not ready).
 * Read and Write take a byte count in BX (zero means 64 KiB) and a
 * buffer at ES:BP; the count must be a multiple of the 256-byte
 * block size.  Address range violations fail with D0h before any bus
 * transaction; errors the HBA reports through Request Sense map 7Fh
 * to 60h and 0Fh to D0h, and anything else to 80h.
 */
int1b_entry:
	pushl	%eax
	pushl	%ecx
	pushl	%edx
	xorw	%ax, %ax
	movw	%ax, %ds
	incb	WA_BUSY
	/* AL must carry class 0 or 8 with a unit number: bits 2-6 clear. */
	movb	0(%bp), %al
	testb	$0x7c, %al
	jnz	service_not_ready
	andb	$0x03, %al
	movb	%al, WA_SASI_UNIT
	/* INITIALIZE runs before the presence check: it is the
	 * operation that establishes which units exist. */
	movb	1(%bp), %al
	andb	$0x0f, %al
	cmpb	$0x03, %al
	je	service_initialize
	call	sasi_unit_ready
	jc	service_not_ready
	movb	1(%bp), %al
	andb	$0x0f, %al
	cmpb	$0x01, %al
	je	service_ok
	cmpb	$0x04, %al
	je	service_sense
	cmpb	$0x05, %al
	je	service_write
	cmpb	$0x06, %al
	je	service_read
	cmpb	$0x07, %al
	je	service_ok
	cmpb	$0x0d, %al
	je	service_format
	cmpb	$0x0f, %al
	je	service_ok
	movb	$0x40, %al
	jmp	service_done
service_not_ready:
	movb	$0x60, %al
	jmp	service_done
service_ok:
	xorb	%al, %al
service_done:
	movb	%al, %ah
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
 * INITIALIZE (AH = 03h).  Reset pulse on the control register (RST
 * is edge-triggered on the 1 -> 0 transition), then publish each
 * unit that answers Test Unit Ready in the fixed-disk bitmap at
 * 055Dh (the DISK_EQUIP word at 055Ch); bits 0 and 1 are this
 * board's two units.  Only those two bits are touched: the byte is
 * shared with the other fixed-disk interfaces.
 */
service_initialize:
	movb	$0x48, %al		/* RST | NRDSW */
	outb	%al, $SASI_OCR
	movb	$0x41, %al		/* NRDSW | INTE */
	outb	%al, $SASI_OCR
	andb	$0xfc, WA_DRIVES
	movb	$0x00, WA_SASI_UNIT
1:
	call	sasi_unit_ready
	jc	2f
	movb	WA_SASI_UNIT, %cl
	movb	$0x01, %al
	shlb	%cl, %al
	orb	%al, WA_DRIVES
2:
	incb	WA_SASI_UNIT
	cmpb	$0x02, WA_SASI_UNIT
	jb	1b
	xorb	%al, %al
	jmp	service_done

/*
 * SENSE (AH = 04h or 84h).  The result is the media type itself;
 * the frame receives the block size (always 256), the cylinder
 * count, and the head/sector counts of the standard geometry.
 * A present unit whose type is outside the standard table reports
 * the block size only, with the generic 0Fh result.
 */
service_sense:
	call	sasi_read_mediatype
	cmpb	$0x07, %al
	je	1f
	movw	$0x0100, 2(%bp)
	movw	WA_SASI_CYLINDERS, %ax
	movw	%ax, 4(%bp)
	movb	WA_SASI_HEADS, %al
	movb	%al, 7(%bp)
	movb	WA_SASI_SECTORS, %al
	movb	%al, 6(%bp)
	movb	WA_SASI_MEDIATYPE, %al
	jmp	service_done
1:
	movw	$0x0100, 2(%bp)
	movw	$0x0000, 4(%bp)
	movw	$0x0000, 6(%bp)
	movb	$0x0f, %al
	jmp	service_done

service_read:
	movb	$0x08, WA_SASI_OPCODE
	jmp	service_transfer
service_write:
	movb	$0x0a, WA_SASI_OPCODE
	/* fall through */

/*
 * READ (AH = 06h/46h) and WRITE (AH = 05h/45h).  The transfer runs
 * in commands of at most 255 blocks; the buffer pointer is kept as
 * a linear address and renormalised per command, so a command never
 * crosses a segment boundary (offset below 16, at most 65280
 * bytes).  DMA uses channel 0, programmed before the command is
 * issued; the HBA registers its channel handler when the data phase
 * begins and holds DREQ until the last block.
 */
service_transfer:
	call	sasi_read_mediatype
	/* Address translation into WA_SASI_LBA. */
	testb	$0x80, 0(%bp)
	jz	transfer_lba_form
	/* CHS form: cylinder = CX, head = DH, sector = DL.  The
	 * sector number is a raw block offset within the track. */
	cmpb	$0x07, WA_SASI_MEDIATYPE
	je	transfer_bad_address
	movw	4(%bp), %ax
	cmpw	WA_SASI_CYLINDERS, %ax
	jae	transfer_bad_address
	movb	7(%bp), %al
	cmpb	WA_SASI_HEADS, %al
	jae	transfer_bad_address
	movb	6(%bp), %al
	cmpb	WA_SASI_SECTORS, %al
	jae	transfer_bad_address
	movzwl	4(%bp), %eax
	movzbl	WA_SASI_HEADS, %ecx
	mull	%ecx
	movzbl	7(%bp), %ecx
	addl	%ecx, %eax
	movzbl	WA_SASI_SECTORS, %ecx
	mull	%ecx
	movzbl	6(%bp), %ecx
	addl	%ecx, %eax
	jmp	transfer_address_done
transfer_lba_form:
	/* LBA form: (DL << 16) | CX, masked to the 21-bit field. */
	movzwl	4(%bp), %eax
	movzbl	6(%bp), %ecx
	shll	$16, %ecx
	addl	%ecx, %eax
	andl	$0x001fffff, %eax
transfer_address_done:
	movl	%eax, WA_SASI_LBA
	/* Byte count: BX, where zero means 64 KiB; the count must be
	 * a multiple of the 256-byte block size. */
	movzwl	2(%bp), %ecx
	testl	%ecx, %ecx
	jnz	1f
	movl	$0x00010000, %ecx
1:
	testl	$0x000000ff, %ecx
	jnz	transfer_bad_count
	movl	%ecx, WA_SASI_BYTES
	/* Range check against the standard geometry, when known. */
	cmpb	$0x07, WA_SASI_MEDIATYPE
	je	2f
	movzwl	WA_SASI_CYLINDERS, %eax
	movzbl	WA_SASI_HEADS, %ecx
	mull	%ecx
	movzbl	WA_SASI_SECTORS, %ecx
	mull	%ecx
	movl	%eax, %edx		/* total blocks */
	movl	WA_SASI_BYTES, %ecx
	shrl	$8, %ecx		/* blocks requested */
	addl	WA_SASI_LBA, %ecx
	cmpl	%edx, %ecx
	ja	transfer_bad_address
2:
	/* Buffer linear address from the frame's ES:BP. */
	movzwl	0x0a(%bp), %eax
	shll	$4, %eax
	movzwl	8(%bp), %ecx
	addl	%ecx, %eax
	movl	%eax, WA_SASI_BUFADDR
transfer_loop:
	movl	WA_SASI_BYTES, %eax
	testl	%eax, %eax
	jz	transfer_ok
	movl	%eax, %ecx
	cmpl	$0x0000ff00, %ecx
	jbe	1f
	movl	$0x0000ff00, %ecx	/* 255 blocks */
1:
	movl	%ecx, WA_SASI_CHUNK
	/* Command block for this chunk. */
	movb	WA_SASI_OPCODE, %al
	movb	%al, WA_SASI_CDB
	movb	WA_SASI_UNIT, %al
	shlb	$5, %al
	movb	WA_SASI_LBA+2, %ah
	andb	$0x1f, %ah
	orb	%ah, %al
	movb	%al, WA_SASI_CDB+1
	movb	WA_SASI_LBA+1, %al
	movb	%al, WA_SASI_CDB+2
	movb	WA_SASI_LBA, %al
	movb	%al, WA_SASI_CDB+3
	movl	WA_SASI_CHUNK, %eax
	shrl	$8, %eax
	movb	%al, WA_SASI_CDB+4
	movb	$0x00, WA_SASI_CDB+5
	/* DMA or programmed I/O, per AH bit 6 of the request. */
	testb	$0x40, 1(%bp)
	jz	transfer_pio
	movb	$0x43, WA_SASI_OCR	/* NRDSW | INTE | DMAE */
	call	sasi_program_dma
	call	sasi_issue
	jmp	transfer_wait
transfer_pio:
	movb	$0x41, WA_SASI_OCR	/* NRDSW | INTE */
	call	sasi_issue
	/* Programmed data phase: ES:DI walks the buffer. */
	movl	WA_SASI_BUFADDR, %eax
	movl	%eax, %ecx
	shrl	$4, %eax
	movw	%ax, %es
	andw	$0x000f, %cx
	movw	%cx, %di
	movw	%cx, %si
	movl	WA_SASI_CHUNK, %ecx
	cmpb	$0x08, WA_SASI_OPCODE
	jne	2f
1:					/* read: HBA -> memory */
	inb	$SASI_CMD, %al
	movb	%al, %es:(%di)
	incw	%di
	decl	%ecx
	jnz	1b
	jmp	transfer_wait
2:					/* write: memory -> HBA */
	movb	%es:(%si), %al
	outb	%al, $SASI_CMD
	incw	%si
	decl	%ecx
	jnz	2b
transfer_wait:
	call	sasi_wait_done
	jc	transfer_timeout
	call	sasi_read_status
	cmpb	$0x00, %al
	jne	transfer_error
	/* Advance to the next chunk. */
	movl	WA_SASI_CHUNK, %eax
	movl	%eax, %ecx
	shrl	$8, %ecx
	movl	WA_SASI_LBA, %edx
	addl	%ecx, %edx
	movl	%edx, WA_SASI_LBA
	movl	WA_SASI_BUFADDR, %edx
	addl	%eax, %edx
	movl	%edx, WA_SASI_BUFADDR
	movl	WA_SASI_BYTES, %edx
	subl	%eax, %edx
	movl	%edx, WA_SASI_BYTES
	jmp	transfer_loop
transfer_error:
	call	sasi_sense_error
	jmp	service_done
transfer_ok:
	xorb	%al, %al
	jmp	service_done
transfer_bad_address:
	movb	$0xd0, %al
	jmp	service_done
transfer_bad_count:
	movb	$0x40, %al
	jmp	service_done
transfer_timeout:
	/* Recover the bus with a reset pulse and fail the request. */
	movb	$0x48, %al
	outb	%al, $SASI_OCR
	movb	$0x41, %al
	outb	%al, $SASI_OCR
	movb	$0x80, %al
	jmp	service_done

/*
 * FORMAT (AH = 0Dh).  The reference SASI format takes the LBA form
 * only: the CHS form fails with D0h, and DL must be zero (else
 * 30h).  The HBA's format-track command fills the addressed track
 * with the format pattern.
 */
service_format:
	testb	$0x80, 0(%bp)
	jnz	1f
	cmpb	$0x00, 6(%bp)
	jne	2f
	movb	$0x41, WA_SASI_OCR
	movb	$0x06, WA_SASI_CDB	/* Format Track */
	movb	WA_SASI_UNIT, %al
	shlb	$5, %al
	movb	%al, WA_SASI_CDB+1
	movb	5(%bp), %al		/* LBA bits 15-8 (CX high) */
	movb	%al, WA_SASI_CDB+2
	movb	4(%bp), %al		/* LBA bits 7-0 (CX low) */
	movb	%al, WA_SASI_CDB+3
	movb	$0x00, WA_SASI_CDB+4
	movb	$0x00, WA_SASI_CDB+5
	call	sasi_issue
	call	sasi_wait_done
	jc	transfer_timeout
	call	sasi_read_status
	cmpb	$0x00, %al
	jne	3f
	xorb	%al, %al
	jmp	service_done
3:
	call	sasi_sense_error
	jmp	service_done
1:
	movb	$0xd0, %al
	jmp	service_done
2:
	movb	$0x30, %al
	jmp	service_done

/*
 * Issue Test Unit Ready for WA_SASI_UNIT as a complete bus
 * transaction.  Returns CF clear when the HBA reported GOOD status.
 * Clobbers EAX, ECX, ESI.
 */
sasi_unit_ready:
	movb	$0x41, WA_SASI_OCR
	movb	$0x00, WA_SASI_CDB	/* Test Unit Ready */
	movb	WA_SASI_UNIT, %al
	shlb	$5, %al
	movb	%al, WA_SASI_CDB+1
	movw	$0x0000, WA_SASI_CDB+2
	movw	$0x0000, WA_SASI_CDB+4
	call	sasi_issue
	call	sasi_wait_done
	jc	1f
	call	sasi_read_status
	cmpb	$0x00, %al
	jne	1f
	clc
	ret
1:
	stc
	ret

/*
 * Select the HBA and send the six command bytes at WA_SASI_CDB.
 * WA_SASI_OCR must already hold the control value for the operation
 * (INTE and NRDSW always set, DMAE added for DMA data phases).  The
 * completion flag is cleared here so sasi_wait_done can observe the
 * status phase that ends the transaction.  Clobbers EAX, ECX, ESI.
 */
sasi_issue:
	movb	WA_SASI_OCR, %al
	outb	%al, $SASI_OCR
	movb	$0x00, WA_SASI_DONE
	movb	$0x01, %al
	outb	%al, $SASI_CMD		/* selection */
	movw	$WA_SASI_CDB, %si
	movw	$0x0006, %cx
1:
	movb	(%si), %al
	outb	%al, $SASI_CMD
	incw	%si
	loop	1b
	ret

/*
 * Wait for the status phase that ends a bus transaction.  The IRQ 9
 * handler records it at 055Fh; the status register is polled as well,
 * with the handler's own two patterns (0ADh masked with 0FDh, 0A1h
 * masked with 0F9h), so the wait also completes while IRQ 9 is still
 * masked at the PIC -- the board is initialised before the main BIOS
 * finishes its PIC setup.  Returns CF set on timeout.  The bound is
 * generous: the HBA raises the status phase 100 us after the data
 * phase, and a full 255-block transfer completes far inside it.
 * Clobbers EAX, ECX.
 */
sasi_wait_done:
	movl	$0x00400000, %ecx
1:
	testb	$0x01, WA_SASI_DONE
	jnz	2f
	inb	$SASI_OCR, %al
	movb	%al, %ah
	andb	$0xfd, %al
	cmpb	$0xad, %al
	je	2f
	movb	%ah, %al
	andb	$0xf9, %al
	cmpb	$0xa1, %al
	je	2f
	decl	%ecx
	jnz	1b
	stc
	ret
2:
	clc
	ret

/*
 * Read the status byte that ends a transaction, then the message
 * byte (always 00h), which returns the bus to the free phase.
 * Returns the status byte in AL.  Clobbers EAX.
 */
sasi_read_status:
	inb	$SASI_CMD, %al
	movb	%al, WA_SASI_STATUS
	inb	$SASI_CMD, %al
	movb	WA_SASI_STATUS, %al
	ret

/*
 * Translate a CHECK status into a service result code through
 * Request Sense: 7Fh (no drive) becomes 60h, 0Fh (bad address)
 * becomes D0h, anything else becomes 80h.  Returns the code in AL.
 * Clobbers EAX, ECX, ESI.
 */
sasi_sense_error:
	movb	$0x41, WA_SASI_OCR
	movb	$0x03, WA_SASI_CDB	/* Request Sense */
	movb	WA_SASI_UNIT, %al
	shlb	$5, %al
	movb	%al, WA_SASI_CDB+1
	movw	$0x0000, WA_SASI_CDB+2
	movw	$0x0000, WA_SASI_CDB+4
	call	sasi_issue
	/* The four sense bytes precede this command's status phase. */
	movw	$WA_SASI_SENSE, %si
	movw	$0x0004, %cx
1:
	inb	$SASI_CMD, %al
	movb	%al, (%si)
	incw	%si
	loop	1b
	call	sasi_wait_done
	jc	2f
	call	sasi_read_status
	movb	WA_SASI_SENSE, %al
	cmpb	$0x7f, %al
	je	3f
	cmpb	$0x0f, %al
	je	4f
2:
	movb	$0x80, %al
	ret
3:
	movb	$0x60, %al
	ret
4:
	movb	$0xd0, %al
	ret

/*
 * Read the drive-type DIP switches and cache the unit's standard
 * geometry in the work area.  While NRDSW is clear the control port
 * reads back the switch byte: unit 0 in bits 5-3, unit 1 in bits
 * 2-0.  Type 7 means absent or a geometry outside the standard
 * table, in which case the cached geometry is zeroed.  Returns the
 * media type in AL.  Clobbers EAX, ECX, ESI.
 */
sasi_read_mediatype:
	movb	$0x01, %al		/* INTE only: NRDSW clear */
	outb	%al, $SASI_OCR
	inb	$SASI_OCR, %al
	movb	%al, %ah
	movb	$0x41, %al		/* restore NRDSW | INTE */
	outb	%al, $SASI_OCR
	movb	%ah, %al
	cmpb	$0x00, WA_SASI_UNIT
	jne	1f
	shrb	$3, %al
1:
	andb	$0x07, %al
	movb	%al, WA_SASI_MEDIATYPE
	movw	$0x0000, WA_SASI_CYLINDERS
	movb	$0x00, WA_SASI_HEADS
	movb	$0x00, WA_SASI_SECTORS
	cmpb	$0x07, %al
	je	2f
	movzbw	%al, %si
	shlw	$2, %si			/* four bytes per entry */
	addw	$sasi_geometry_table, %si
	movb	%cs:(%si), %al
	movb	%al, WA_SASI_HEADS
	movb	%cs:1(%si), %al
	movb	%al, WA_SASI_SECTORS
	movw	%cs:2(%si), %ax
	movw	%ax, WA_SASI_CYLINDERS
2:
	movb	WA_SASI_MEDIATYPE, %al
	ret

/*
 * Program DMA channel 0 for the chunk at WA_SASI_CHUNK bytes and
 * the linear buffer address WA_SASI_BUFADDR.  A SASI read fills
 * memory (8237 mode 44h), a SASI write drains it (mode 48h); both
 * are single-transfer with address increment.  The controller is
 * armed here, before the command is issued; the HBA registers its
 * channel handler and holds DREQ when the data phase begins.
 * Clobbers EAX.
 */
sasi_program_dma:
	movb	$0x04, %al
	outb	%al, $0x15		/* mask channel 0 */
	xorb	%al, %al
	outb	%al, $0x19		/* clear the byte flip-flop */
	movb	$0x44, %al
	cmpb	$0x08, WA_SASI_OPCODE
	je	1f
	movb	$0x48, %al
1:
	outb	%al, $0x17		/* mode */
	movl	WA_SASI_BUFADDR, %eax
	outb	%al, $0x01		/* address low */
	shrl	$8, %eax
	outb	%al, $0x01		/* address high */
	shrl	$8, %eax
	outb	%al, $0x27		/* channel 0 page */
	movl	WA_SASI_CHUNK, %eax
	decl	%eax
	outb	%al, $0x03		/* count low */
	shrl	$8, %eax
	outb	%al, $0x03		/* count high */
	movb	$0x00, %al
	outb	%al, $0x15		/* unmask channel 0 */
	ret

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

/*
 * Standard SASI drive geometry by media type, the table the
 * genuine board's DIP switches select from: heads, sectors per
 * track (always 33), cylinders.  All blocks are 256 bytes.
 */
sasi_geometry_table:
	.byte	4, 33
	.word	153
	.byte	4, 33
	.word	310
	.byte	6, 33
	.word	310
	.byte	8, 33
	.word	310
	.byte	4, 33
	.word	615
	.byte	6, 33
	.word	615
	.byte	8, 33
	.word	615

	/* Keep the image exactly within the board's 8 KiB ROM aperture. */
	.org	0x1fff
	.byte	0xff
