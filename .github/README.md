# pc98-legacy

## Purpose

`pc98-legacy` is the consolidation branch for all of the PC-98 work in
this fork.  Before this branch existed, that work was scattered across
many local topic branches in the main working tree, several branches
that only ever existed on the fork remote (developed on a second,
Windows-based machine), and two uncommitted worktrees.  This branch
gathers all of it into a single line of history so it can be built,
tested and used as one tree.

The branch is an integration branch: it was assembled by cherry-picking
the source commits onto the base below, in dependency order, keeping
the original authorship and commit messages.  Where two lines of
development had implemented the same feature, the later, more complete
version was kept and the duplicate was dropped (noted per area below).
Two pieces of uncommitted work were committed here for the first time
(the BASIC boot handover and the katakana key completion).  One
integration fix, found by the boot verification described below, was
authored on this branch.  Nothing on this branch has been pushed
anywhere, and no source branch was deleted.

Base: `51695ad57d` — the tip of the local main line
(`pc98-fdd-unit-map`) at the time of consolidation, which already
contained the floppy image formats (D88/FDI/NFD), 2DD 256-byte sector
support, the FDC byte-stream fallback, the floppy unit-to-drive-letter
mapping at POST, the user-defined character (gaiji) BIOS calls, the
generated-font graphic characters, the 24+1 text partition support,
the memory-switch sound byte machine property and the SSG idle-port
reads.

## Trying it out

The branch boots floppy images in the D88, FDI and NFD formats
(including 2DD disks with 256-byte sectors) as well as raw images,
and hard-disk images over IDE and SASI.

For interactive use there is a small GTK launcher in a companion
repository,
[qemu-pc98-launcher](https://github.com/saitamanistan/qemu-pc98-launcher):
it starts the machine, swaps or ejects floppy images in a running
guest, attaches a host folder as a shared drive, and toggles the
options used most while testing (the sound board and its IRQ, the
execution-speed limit, and BIOS call logging).

## Firmware ROM sets

Use the standard ROM set from `roms/pc98bios`. It is staged into
QEMU's default firmware directory, so the launcher, `run-pc98.sh` and
the functional tests all run it without any `-L` option; it is the
set this branch is developed and verified against.

The `roms/pc98bios-extended` tree is a mirror of the same BIOS
sources (identical linker script and blob sizes) staged into the
`pc-bios/pc98bios-extended/` subdirectory; it is used only when that
directory is passed explicitly with `-L`. Despite the name it is not
a different or newer BIOS. Treat `roms/pc98bios` as the source of
truth: make BIOS changes there, mirror them into the extended tree,
and rebuild the blobs in both trees (`make qemu-blobs`), so the two
do not drift apart.

## Development direction

New BIOS-visible functionality goes into separate ROM banks, on
the pattern of the existing IDE and SCSI ROMs: a bank implements
its services behind the registration and dispatch mechanisms the
BIOS already provides (such as the INT 1Bh registration table),
and the main BIOS body stays limited to the core dispatch and the
built-in handlers.

The main BIOS body is effectively full (51 bytes of slack when
this was written), so only small fixes and dispatch changes belong
there; when overflow code is unavoidable it goes into the free
tail region of the image, as the INT 1Bh machine-split change
does. Anything substantial is a new bank, not a bigger main body.

## Changes included

### Keyboard, Japanese input and FEP

- Compat BIOS keyboard handling aligned with real firmware: modifier
  key presses are no longer buffered as readable key data (they only
  update the shift-state byte), and Ctrl+XFER is reported to the
  guest as the key data word B500h.  This is the trigger a resident
  Japanese input driver hooks to toggle Japanese mode, and it is what
  makes such a driver work under this BIOS for the first time.
  (from `fork/pc98-jp-keyboard`)
- Host-layout character mapping in the keyboard device: characters are
  produced from the host keyboard layout instead of a fixed table, so
  shifted punctuation is entered correctly from a non-Japanese host
  keyboard.  The earlier US-layout machine option was removed again by
  the same line of work once the host-layout mapping replaced it.
  (from `fork/pc98-jp-keyboard`)
- While Ctrl is held, key data is taken from the physical key position
  so Ctrl chords reach the guest unshifted by the layout mapping; Ctrl
  key auto-repeat is ignored so a held Ctrl does not retrigger the
  chord.  (from `fork/pc98-jp-keyboard`)
- The FEP status row (the 25th text row) is shown while a conversion
  is active, including while Ctrl is held.  The base already carried
  an equivalent, more complete implementation of the status-row
  rendering, so the duplicate implementation from the keyboard branch
  was dropped and only its documentation and the device-side parts
  were taken.  (from `fork/pc98-jp-keyboard`; supersedes
  `fork/pc98-fep-status` and `fork/test/pc98-status-row`)
- An Alt+top-left-key combination acts as an XFER substitute for
  keyboards without a dedicated conversion key.
  (from `fork/pc98-jp-keyboard`)
- JP 106/109 keymap completion in the AT-to-PC-98 translation table:
  the JIS kana keys (AT 70h, 77h and 78h) now map to the PC-98 kana
  lock key instead of being discarded, and the keys next to the space
  bar map to XFER/NFER.  The 70h mapping came from the keyboard
  branch; the 77h/78h mappings were completed during consolidation
  from an uncommitted worktree change.
  (from `fork/pc98-jp-keyboard` and the katakana worktree)
- Keyboard state is carried across VM migration/save-restore.
  (from `fork/pc98-jp-keyboard`)

### BIOS

- INT 1Bh accepts the legacy floppy device classes (20h, 40h, 50h)
  that early floppy loaders use for every call, and implements the
  AH=0Eh density/surface mode set with the mode bytes at 0493h/05CAh.
  (from `pc98-legacy-fdd-classes`)
- INT 1Bh device class 00h is split by AH bit 4: the fixed-disk boot
  chain uses class 00h with AH=06h/46h, while legacy floppy loaders
  use class 00h with AH=56h.  Bit 4 clear goes to the fixed-disk
  path, bit 4 set to the floppy handler.  (integration fix, authored
  on this branch; see Verification)
- The BASIC boot floppy handover at E800h is implemented: a bootable
  BASIC-system floppy is loaded through the four-step protocol
  (INT C6h/DI=2Dh, INT B4h FCB construction, INT C6h/DI=2Eh load,
  INT C6h/DI=0 execute), so machine-code BASIC-system disks boot
  instead of stopping at the ROM BASIC stub prompt.
  (from the uncommitted basic-boot worktree)
- A `basic-rom` machine property (both machine types) names a
  32 KiB ROM BASIC image file loaded as firmware bank 2 in place
  of the bank the firmware search path supplies; without it the
  bundled stub bank is used.  Interpreter banks are built by the
  separate pc98-basic-rom project and are deliberately not
  bundled here.

### SASI hard disk

- A `pc98-sasi` device models the early SASI hard-disk board
  (I/O ports 80h/82h, DMA channel 0, IRQ 9) with its own free
  BIOS ROM in the D0000h window.  The ROM claims INT 1Bh
  classes 0 and 8 at POST and implements the full INT 1Bh
  service (PIO and DMA transfers) for up to two units.
- Attach drives with `-device pc98-sasi,drive0=<id>,drive1=<id>`
  and give each unit its geometry with the `cylinders<N>`,
  `heads<N>` and `sectors<N>` properties.  The device never
  parses image headers itself; geometry comes from the image
  header (the launcher fills it in for .hdi/.nhdi images).  A
  `romfile` property can substitute another ROM image for the
  bundled free one.
- Transfers are byte offsets into the backing file, so disks
  with 256-byte sectors work with their native geometry (for
  example the standard 310-cylinder / 4-head / 33-sector
  layout).  The IDE path only presents 512-byte sectors with a
  fixed geometry and cannot boot such disks.
- Both machine types boot and serve SASI disks: pc9821 through
  its registration-table dispatch, and pc9801 through the
  legacy dispatcher, which publishes the registered owner for
  classes 0 and 8 instead of always naming the IDE ROM.

### Display and palette

- The 16-colour analog palette conversion is linear (register value
  times 17), matching the reference emulator behaviour measured on
  real captures; the earlier per-machine boost curve was withdrawn.
  (from `pc98-palette-machine-scale`)
- A display-side `brightness` machine property (100-200, default 100)
  applies a gamma curve to the presented palette only.  Guest-visible
  palette state and readback are unchanged, and 100 is bit-exact with
  the previous output.  (from `pc98-display-brightness`)

### Tests and documentation

- A functional test for the INT 18h key-data contract (including the
  Ctrl+XFER B500h encoding) and for the host-layout character mapping,
  with the keymap factored into a shared header so the device and the
  test use one table.  (from `fork/pc98-jp-keyboard`)
- Functional tests for the legacy floppy classes, the BASIC boot
  handover, the linear palette and the brightness property.
- Machine documentation updates for the keyboard and status-row
  behaviour.  (from `fork/pc98-jp-keyboard`)

## Verification

Built with the normal configure line for this tree
(`--target-list=i386-softmmu`, SDL display); the build completes
cleanly and both compat-BIOS ROM images rebuild without errors.

- Functional suite `tests/functional/i386/test_pc98_fdd_boot.py`:
  23/23 pass, including the tests for the legacy floppy classes, the
  BASIC boot handover, the INT 18h key data, the palette conversion
  and the brightness property.
- Qtests `tests/qtest/pc98-machine-test.c`: 39/41 pass.  The two
  failures (`opna/pcm-fifo-irq` and `vvfat98/boot-layout`) fail
  identically on the unmodified base build; they are pre-existing
  and were not introduced by this consolidation.
- DOS hard-disk boot smoke test: a DOS hard-disk image boots to its
  menu and to a command prompt.  This check caught a real regression
  during consolidation: the legacy floppy-class routing originally
  also claimed device class 00h, which the DOS boot chain uses for
  the fixed disk, so the machine fell back to the BASIC stub.  A
  traced boot showed the kernel load uses AH=46h while the IPL uses
  AH=06h, and that AH bit 4 separates those calls from the legacy
  floppy form (AH=56h); the split described under BIOS above is the
  result, after which both the DOS boot and the legacy-class test
  pass.
- SASI hard-disk checks: a 256-byte-sector hard-disk image
  boots to its DOS prompt on both machine types through
  `-device pc98-sasi`, and a file the guest writes in one boot
  is read back in the next; the write/read behaviour and the
  sense/geometry answers were compared against the reference
  SASI implementation with no divergences.  With the SASI
  change in, the functional suite passes 26/26 and the qtest
  tally is unchanged at 39/41 (the same two pre-existing
  failures).
- Japanese input spot check: at the DOS prompt, Ctrl+XFER switches
  the resident NEC AI conversion driver into Japanese mode (its
  status line appears on the 25th row), roman-letter input produces
  kana, and the conversion key produces kanji candidates.  Before
  this consolidation the driver could not be activated at all under
  the Linux-hosted build; the B500h key-data encoding from the
  keyboard branch is what fixes it.

## Known remaining gaps

- The INT 1Bh AH=04h write-protect handling experiment was
  deliberately not integrated; it remains an uncommitted local
  experiment by decision of the author.
- Interpreter-driven BASIC-system disks still do not reach their
  programs: the boot handover loads the system, but there is no
  BASIC interpreter runtime in the ROM to run interpreted programs.
  Machine-code BASIC-system disks boot.  No freely distributable
  ROM-resident BASIC interpreter exists to fill this gap.
- Several BIOS functions remain unimplemented (for example the
  INT 18h AH=0Fh text scroll partitions); that survey is tracked
  separately and was out of scope for this consolidation.
- The two pre-existing qtest failures listed under Verification are
  unchanged: the OPNA PCM FIFO interrupt test and the vvfat boot
  layout test.
- A set of genuine ROM images used together with the IDE controller
  stops with a ROM checksum error in POST; this is a separate known
  issue in the memory/ROM banking code and predates this branch.
- Vertical-sync is not delivered to the guest as IRQ2, which a class
  of resident sound drivers waits for; whether to implement that is
  an open design question.
- The katakana key table change is integrated and the final table
  was verified, but the standalone end-to-end verification of that
  change on its own branch was still in progress when the
  consolidation was made.
