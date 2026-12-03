/*
 * QEMU NEC PC-9821 keyboard
 *
 * Copyright (c) 2026 Awe Morris
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */
#ifndef HW_INPUT_PC98_KBD_H
#define HW_INPUT_PC98_KBD_H

#include <stdbool.h>

#include "hw/isa/isa.h"
#include "qom/object.h"

#define TYPE_PC98_KBD "pc98-kbd"
OBJECT_DECLARE_SIMPLE_TYPE(Pc98KbdState, PC98_KBD)

/*
 * Display-side hints for the FEP status row.  NECAI clears the mode
 * indicators while Ctrl is held, leaving only its resident label.  The
 * video device uses these to keep that row visible while Ctrl is held
 * with the FEP on, while still showing the normal page-0 indicators when
 * the FEP is off or a Ctrl+XFER toggle is in progress.
 *
 * pc98_kbd_fep_tracked records that a Ctrl+XFER toggle has actually been
 * seen, so the tracked on/off state in pc98_kbd_fep_active is known to
 * be in sync with the guest FEP.  Until then the video device falls
 * back to guessing the FEP state from the status row's contents, which
 * also covers FEPs that were already active before any toggle key was
 * pressed.
 *
 * They are not guest-visible state.
 */
extern bool pc98_kbd_fep_active;
extern bool pc98_kbd_ctrl_xfer;
extern bool pc98_kbd_fep_tracked;

#endif
