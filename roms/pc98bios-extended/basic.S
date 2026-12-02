/*
 * PC-98 ROM BASIC bank (bank 2) -- clean-room BASIC interpreter.
 *
 * The bank image is the interpreter built by the pc98-basic-rom
 * project: a clean-room N88-BASIC(86)-compatible interpreter core
 * (tokenized program format, LIST/RUN, core language statements)
 * together with the measured boot machinery -- the segment-0060
 * work-area cold start, the INT C6h resident-system registration
 * scan and four-step handover, and the files-prompt fallback.
 * Its source lives in that project; the built 32 KiB bank is
 * checked in here as basic-image.bin, the same way pc98font.bin
 * is checked in because its input is not bundled, and this file
 * is only the link wrapper the bank Makefile expects.
 *
 * The image satisfies the bank contract on its own: entry jumps
 * at offsets 0/3/6, the PC98BAS1 signature at offset 0x40,
 * exactly 32 KiB, and a byte sum of 0 (mod 256), so the
 * Makefile's padding and final-byte adjustment are no-ops.
 */
	.section .text
	.globl _start
_start:
	.incbin "basic-image.bin"
