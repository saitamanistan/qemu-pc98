/*
 * PC-98 ROM BASIC bank (bank 2) -- cold-start and boot stub.
 *
 * The main BIOS pages this 32 KiB bank into the F8000h window to boot
 * BASIC.  Two architectural entry points reach this code:
 *
 *   - the BIOS BASIC-boot service, which enters offset 0000h here
 *     (the equivalent of the original firmware's E800:0000 entry);
 *   - a disk IPL that loads a resident system program and far-jumps
 *     to the BASIC area at E800:0002; the main BIOS image carries a
 *     trampoline there that pages this bank in and enters offset
 *     0003h here.  Offset 0006h is the INT 1Eh service entry reached
 *     the same way from E800:000A.
 *
 * The cold start below mirrors the original firmware's measured
 * behaviour (see the qemu-pc98 working notes): it publishes the
 * BASIC work area in segment 0060h, installs the interrupt vectors
 * that resident programs register through the table at the start of
 * their load image, and hands control to such a program by issuing
 * INT C6h with DI = 002Dh -- the resident program supplies that
 * handler itself.  When no program is resident it falls back to the
 * historical stub behaviour: the "How many files" prompt, the banner
 * and an idle Ok prompt.  There is still no BASIC interpreter.
 *
 * Entry state: CS = F800h (this bank paged into the window), DL =
 * entry kind set by the entry stubs below (0 = boot service,
 * 1 = disk IPL, 2 = INT 1Eh).  Everything else is inherited.
 *
 * The image is copied to RAM segment 9000h before use so the BIOS
 * bank can be paged back in for INT 18h/1Bh services.
 */

	.code16
	.text

	.equ	BASIC_MAGIC_OFFSET,	0x40
	.equ	BASIC_RAM_SEG,		0x9000
	.equ	BASIC_BANK_SELECT,	0xe4
	.equ	ROM_BANK_PORT,		0x43f
	.equ	ROM_BANKFLIP_PORT,	0x43d
	.equ	BASIC_WORK_SEG,		0x0060
	.equ	BASIC_RAM_OFF,		0x8000

	.globl	_start
_start:
entry_service:
	.byte	0xeb, (service_go - entry_service - 2)
	.byte	0x90
entry_direct:
	.byte	0xeb, (direct_go - entry_direct - 2)
	.byte	0x90
entry_syscall:
	.byte	0xeb, (syscall_go - entry_syscall - 2)
	.byte	0x90

service_go:
	movb	$0, %dl
	jmp	bootstrap
direct_go:
	movb	$1, %dl
	jmp	bootstrap
syscall_go:
	movb	$2, %dl
	jmp	bootstrap

	.org	BASIC_MAGIC_OFFSET
basic_magic:
	.ascii	"PC98BAS1"

	/*
	 * Copy this image to BASIC_RAM_SEG:0000 and continue there.
	 * DL (entry kind) is preserved across the copy.
	 */
bootstrap:
	cli
	cld
	pushw	%ds
	pushw	%cs
	popw	%ds
	xorw	%si, %si
	movw	$BASIC_RAM_SEG, %ax
	movw	%ax, %es
	xorw	%di, %di
	movw	$image_end, %cx
	shrw	$1, %cx
	incw	%cx
	rep	movsw
	popw	%ds
	ljmp	$BASIC_RAM_SEG, $(ram_entry - _start)

	/*
	 * RAM-resident entry.  CS = BASIC_RAM_SEG, DL = entry kind.
	 * Give ourselves a stack in the same segment, record the entry
	 * kind, page the BIOS bank back in, then dispatch.
	 */
ram_entry:
	movw	%cs, %ax
	movw	%ax, %ss
	movw	$BASIC_RAM_OFF, %sp
	movb	%dl, %cs:entry_kind
	movw	$ROM_BANKFLIP_PORT, %dx
	movb	$0x02, %al
	outb	%al, %dx
	cmpb	$2, %dl
	je	int1e_handler
	/* fall through to the cold start */

	/*
	 * Cold start.  Mirrors the original firmware's sequence; all
	 * work-area cells are offsets in segment 0060h unless an
	 * explicit %es: override names the segment-0 BIOS cells.
	 */
cold_start:
	/*
	 * The 0500h flag bit 40h marks the system area at segment
	 * 1000h as occupied.  The firmware's POST sets it for a
	 * resident system; its boot-service entry clears it again.
	 * The compat POST never sets it, so the direct entry -- an
	 * IPL that has just loaded a system at 1000h -- sets it
	 * here, and the boot-service entry clears it, as the
	 * firmware's two entries do.
	 */
	cmpb	$0, %cs:entry_kind
	jnz	cs_direct
	xorw	%ax, %ax
	movw	%ax, %ds
	andb	$0xbf, 0x0500
	jmp	cs_flags_done
cs_direct:
	xorw	%ax, %ax
	movw	%ax, %ds
	orb	$0x40, 0x0500
cs_flags_done:
	xorw	%ax, %ax
	movw	%ax, %ds
	orb	$0x20, 0x0500
	cli
	cld
	movw	$BASIC_WORK_SEG, %ax
	movw	%ax, %ds
	movw	%ax, %ss
	movw	%ax, %es
	movw	$0xf000, %sp
	sti

	/* DIP switch byte, if the mode cell has not been filled. */
	cmpb	$0, 0x1594
	jne	2f
	xorw	%ax, %ax
	movw	%ax, %es
	inb	$0x31, %al
	movb	%al, %es:0x05c0
	pushw	%ss
	popw	%es
2:
	andb	$0x7f, 0x0451

	/* IVT[1Eh] = E800:000A, the main image's service trampoline. */
	xorw	%ax, %ax
	movw	%ax, %es
	movw	$0x000a, %es:0x0078
	movw	$0xe800, %es:0x007a
	pushw	%ss
	popw	%es

	/* Zero the two work areas. */
	xorb	%al, %al
	movw	$0x06a0, %di
	movw	$0x00c8, %cx
	rep	stosb
	movw	$0x1400, %di
	movw	$0x01b2, %cx
	rep	stosb

	/*
	 * Program area: 1000h, or 1600h with 1000h recorded as the
	 * system area when the 0500h flag bit 40h is set.  The switch
	 * bytes live in segment 0, as the firmware reads them.
	 */
	xorw	%ax, %ax
	movw	%ax, %es
	movw	$0x1000, %bx
	movb	%es:0x0500, %al
	movb	%al, %cs:sys_flags
	testb	$0x40, %al
	je	3f
	movw	%bx, 0x1400
	movw	$0x1600, %bx
3:
	movw	%bx, 0x1410
	pushw	%ss
	popw	%es

	/* The 1429h flag from the 0500h/0501h switch bits. */
	xorw	%ax, %ax
	movw	%ax, %es
	movb	%es:0x0501, %cl
	movb	%cl, %cs:file_count_bits
	pushw	%ss
	popw	%es
	movb	%cs:sys_flags, %al
	xorb	%bl, %bl
	testb	$0x40, %cl
	jne	4f
	testb	$0x08, %al
	je	5f
	jmp	6f
4:
	testb	$0x10, %al
	je	5f
6:
	incb	%bl
5:
	movb	%bl, 0x1429

	/* File-buffer size from the low bits of 0501h. */
	movb	%cs:file_count_bits, %cl
	andw	$0x0007, %cx
	movw	$0x2000, %bx
	movw	%bx, %dx
	jcxz	7f
8:
	addw	%dx, %bx
	loop	8b
7:
	movw	%bx, 0x1402
	movw	%bx, 0x1404
	movw	%ss, %ax
	movw	%ax, 0x140e

	/* Top-of-memory cell, clamped the way the firmware clamps it. */
	movw	%bx, %ax
	subw	0x1410, %ax
	shrw	$1, %ax
	cmpb	$0x10, %ah
	jb	9f
	movw	$0x0fff, %ax
9:
	addw	0x1410, %ax
	movw	%ax, 0x06a2
	movw	$0xf9fe, 0x06ac

	/*
	 * Front-end block: the firmware copies its string and data
	 * block into the work segment at 0AB4h; ours carries this
	 * stub's own texts.
	 */
	pushw	%ds
	pushw	%cs
	popw	%ds
	movw	$(frontend_block - _start), %si
	movw	$0x0ab4, %di
	movw	$(frontend_block_end - frontend_block), %cx
	rep	movsb
	popw	%ds

	/* VRAM probe: a write to A000:0001 must read back. */
	movw	$0xa000, 0x1412
	movw	0x1412, %es
	movb	$0x12, %al
	movb	%al, %es:0x0001
	movb	%es:0x0001, %ah
	cmpb	%ah, %al
	je	10f
	movb	$1, 0x157e
10:
	pushw	%ss
	popw	%es

	/* Remaining fixed cells of the startup state. */
	movw	$0x0202, 0x1406
	movw	$0x1b00, %ax
	movw	%ax, 0x1408
	movw	%ax, 0x15ae
	addw	$0x0200, %ax
	movw	%ax, 0x06a4

	/* Stack bookkeeping cells and the runtime stack itself. */
	movw	0x06ac, %ax
	subw	$0x0200, %ax
	movw	%ax, 0x06aa
	movw	%ax, %sp
	subw	$0x0400, %ax
	movw	%ax, 0x06a8
	movw	0x06a2, %ax
	subw	0x1410, %ax
	movb	$4, %cl
	shlw	%cl, %ax
	movw	%ax, 0x1582
	subw	$0x0800, %ax
	movw	%ax, 0x1580
	movw	%ax, 0x06b2

	/* Interpreter-facing pointers and mode cells. */
	movw	$(int_default - _start), 0x140a
	movw	%cs, 0x140c
	movw	$0x2471, 0x14ac
	movw	$0x0f00, 0x1574
	movw	$0x1000, 0x1576
	movw	$0x00ff, 0x153a
	movw	$0x00ff, 0x153c
	movw	$0x00ff, 0x153e
	movw	$0x00ff, 0x1540

	/*
	 * Interrupt vectors: record SS at 05FEh, park INT C6h and
	 * INT B4h on our own defaults, then install whatever the
	 * resident images in segments 1000h/1200h/1400h register
	 * through their load-image tables.
	 */
	xorw	%ax, %ax
	movw	%ax, %es
	movw	%ss, %es:0x05fe
	movw	$(c6_default - _start), %es:0x0318
	movw	$BASIC_RAM_SEG, %es:0x031a
	movw	$(int_default - _start), %es:0x02d0
	movw	$BASIC_RAM_SEG, %es:0x02d2
	pushw	%ss
	popw	%es
	movw	$0x1000, %bx
	call	scan_segment
	movw	$0x1200, %bx
	call	scan_segment
	movw	$0x1400, %bx
	call	scan_segment

	/* Announce the disk system and hand over, if a program came. */
	movw	$0, 0x0436
	movw	$0, 0x0438
	pushw	%cs
	popw	%ds
	movw	$disk_version_text, %si
	call	puts

	xorw	%ax, %ax
	movw	%ax, %es
	movw	%es:0x0318, %ax
	cmpw	$(c6_default - _start), %ax
	jne	11f
	movw	%es:0x031a, %ax
	cmpw	$BASIC_RAM_SEG, %ax
	je	no_program
11:
	pushw	%ss
	popw	%es
	pushw	%ss
	popw	%ds
	xorw	%ax, %ax
	xorw	%bp, %bp
	movw	$0x0001, %bx
	xorw	%cx, %cx
	movw	$0x002d, %di
	int	$0xc6

	/*
	 * The service returns the resident system's file count in
	 * AL, or FFh when there is no resident system.  The firmware
	 * stores the count at 0504h and starts the system through
	 * its INT B4h vector, with BP carried through the 06A4h
	 * cell; the B4h call normally does not return.  FFh instead
	 * leads to the files prompt below.
	 */
	cmpb	$0xff, %al
	je	no_program
	movb	%al, 0x0504
	xorw	%ax, %ax
	movw	%ax, %es
	movw	%es:0x02d0, %ax
	cmpw	$(int_default - _start), %ax
	jne	13f
	movw	%es:0x02d2, %ax
	cmpw	$BASIC_RAM_SEG, %ax
	je	finish_stub
13:
	pushw	%ss
	popw	%es
	pushw	%ss
	popw	%ds
	movw	0x06a4, %bp
	int	$0xb4
	movw	%bp, 0x06a4

	/*
	 * Finally the firmware issues the load service, INT C6h
	 * with DI = 002Eh, and when it returns, the execute service,
	 * INT C6h with DI = 0000h, which starts the loaded system.
	 * The execute call does not return for a system that takes
	 * over the machine.
	 */
	xorw	%ax, %ax
	xorw	%bp, %bp
	movw	$0x0001, %bx
	xorw	%cx, %cx
	movw	$0x002e, %di
	int	$0xc6
	xorw	%ax, %ax
	xorw	%bp, %bp
	xorw	%bx, %bx
	xorw	%cx, %cx
	xorw	%di, %di
	int	$0xc6
	jmp	finish_stub

	/*
	 * No resident program: the historical stub behaviour -- the
	 * files prompt with a blocking read, the banner and an idle
	 * Ok prompt.  DS = CS from here on.
	 */
no_program:
	movw	$BASIC_WORK_SEG, %ax
	movw	%ax, %ss
	movw	$0xf000, %sp
	call	display_and_prompt
	call	read_file_count
	jmp	finish_stub

	/* Banner, byte count and Ok, then idle.  DS = CS. */
finish_stub:
	pushw	%cs
	popw	%ds
	pushw	%cs
	popw	%es
	movw	$banner_text, %si
	call	puts
	movw	$bytes_text, %si
	call	puts
	movw	$ok_text, %si
	call	puts
1:
	hlt
	jmp	1b

	/*
	 * Initialise the text display and print the files prompt.
	 * Leaves DS = CS; the stack is the caller's.
	 */
display_and_prompt:
	pushw	%cs
	popw	%ds
	pushw	%cs
	popw	%es

	/* Text display: 80x25, then home the stub cursor. */
	movb	$0x16, %ah
	movb	$0x20, %dl
	movb	$0xe1, %dh
	int	$0x18
	movb	$0x11, %ah
	movb	$0x00, %dl
	int	$0x18
	movb	$0, cursor_row
	movb	$0, cursor_col

	movw	$prompt_text, %si
	call	puts
	ret

	/*
	 * INT 1Eh service entry.  The firmware's gate switches to the
	 * BASIC stack and dispatches into the interpreter; with no
	 * interpreter present this is a no-op return.
	 */
int1e_handler:
	iret

	/* Default INT C6h target: report "no system program". */
c6_default:
	movb	$0xff, %al
	iret

	/* Default target for vectors a program may register. */
int_default:
	iret

	/*
	 * Install the vectors a resident image registers.  BX is the
	 * image segment; the image starts with a word count, a reserved
	 * word, then count pairs of (interrupt number, handler offset).
	 * Implausible tables are ignored.  Clobbers AX, CX, DX, SI, DI,
	 * DS and ES; preserves BX.
	 */
scan_segment:
	pushw	%ds
	pushw	%es
	movw	%bx, %ds
	xorw	%si, %si
	lodsw
	testb	%ah, %ah
	jnz	2f
	testb	%al, %al
	jz	2f
	cmpb	$16, %al
	ja	2f
	movb	%al, %dl
	lodsw				/* reserved word */
	testw	%ax, %ax
	jnz	2f
	xorw	%ax, %ax
	movw	%ax, %es
1:
	lodsw				/* interrupt number */
	xorb	%ah, %ah
	movw	%ax, %di
	shlw	$1, %di
	shlw	$1, %di
	lodsw				/* handler offset */
	stosw
	movw	%bx, %ax
	stosw
	decb	%dl
	jnz	1b
2:
	popw	%es
	popw	%ds
	ret

	/*
	 * Read one file-count digit string (0-15), echoing input.
	 * Returns the count in AL, or FFh when no digit was entered.
	 */
read_file_count:
	xorb	%bl, %bl		/* accumulated value */
	xorb	%dl, %dl		/* digit-seen flag */
1:
	movb	$0x00, %ah
	int	$0x18
	cmpb	$0x0d, %al
	je	3f
	cmpb	$'0', %al
	jb	1b
	cmpb	$'9', %al
	ja	1b
	movb	%al, %cl
	subb	$'0', %cl
	movb	%bl, %al
	movb	$10, %ch
	mulb	%ch
	addb	%cl, %al
	cmpb	$15, %al
	ja	1b
	movb	%al, %bl
	movb	$1, %dl
	movb	%cl, %al
	addb	$'0', %al
	call	putc
	jmp	1b
3:
	movb	$'\n', %al
	call	putc
	testb	%dl, %dl
	jz	4f
	movb	%bl, %al
	ret
4:
	movb	$0xff, %al
	ret

puts:
	lodsb
	testb	%al, %al
	jz	1f
	call	putc
	jmp	puts
1:
	ret

	/*
	 * Write one character to text VRAM (page 0 at A000h, attribute
	 * page at A200h) and move the hardware cursor.  DS must be CS.
	 */
putc:
	cmpb	$'\n', %al
	je	putc_newline
	pushw	%bx
	pushw	%cx
	pushw	%dx
	pushw	%es
	movb	cursor_row, %dh
	movb	cursor_col, %dl
	movb	%dh, %bl
	xorb	%bh, %bh
	shlw	$1, %bx
	movw	row_offsets(%bx), %bx
	movb	%dl, %cl
	xorb	%ch, %ch
	shlw	$1, %cx
	addw	%cx, %bx
	movw	$0xa000, %cx
	movw	%cx, %es
	xorb	%ah, %ah
	movw	%ax, %es:(%bx)
	movb	$0xe1, %es:0x2000(%bx)
	popw	%es
	incb	%dl
	cmpb	$80, %dl
	jb	2f
	xorb	%dl, %dl
	incb	%dh
2:
	movb	%dh, cursor_row
	movb	%dl, cursor_col
	movb	%dl, %al
	movb	%dh, %ah
	call	set_cursor
	popw	%dx
	popw	%cx
	popw	%bx
	ret
putc_newline:
	pushw	%dx
	movb	$0, cursor_col
	movb	cursor_row, %dh
	incb	%dh
	movb	%dh, cursor_row
	xorb	%al, %al
	movb	%dh, %ah
	call	set_cursor
	popw	%dx
	ret

	/* INT 18h AH=13h: AL = column, AH = row. */
set_cursor:
	pushw	%bx
	movb	%al, %bl
	movb	%ah, %bh
	movb	$0x13, %ah
	movb	%bl, %dl
	movb	%bh, %dh
	int	$0x18
	popw	%bx
	ret

entry_kind:
	.byte	0
sys_flags:
	.byte	0
file_count_bits:
	.byte	0
cursor_row:
	.byte	0
cursor_col:
	.byte	0

row_offsets:
	.word	0x0000, 0x00a0, 0x0140, 0x01e0, 0x0280, 0x0320
	.word	0x03c0, 0x0460, 0x0500, 0x05a0, 0x0640, 0x06e0
	.word	0x0780, 0x0820, 0x08c0, 0x0960, 0x0a00, 0x0aa0
	.word	0x0b40, 0x0be0, 0x0c80, 0x0d20, 0x0dc0, 0x0e60
	.word	0x0f00

disk_version_text:
	.asciz	"Disk version\n"
prompt_text:
	.asciz	"How many files(0-15)? "
banner_text:
	.asciz	"N-88 BASIC(86) compatible stub version 2.0\nCopyright (C) 2026 PC-9800 Lovers\n"
bytes_text:
	.asciz	"65536 Bytes free\n"
ok_text:
	.asciz	"Ok\n"

	/*
	 * The block mirrored into the work segment at 0AB4h.  On the
	 * firmware this range carries the interpreter's string table;
	 * here it carries this stub's own texts so the work segment
	 * holds the same kind of data in the same place.
	 */
frontend_block:
	.asciz	"Disk version\n"
	.asciz	"How many files(0-15)? "
	.asciz	"N-88 BASIC(86) compatible stub version 2.0\n"
	.asciz	"Bytes free\n"
	.asciz	"Ok\n"
frontend_block_end:

image_end:
