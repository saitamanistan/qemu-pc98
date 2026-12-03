/*
 * QEMU NEC PC-9821 keyboard (8251-style SIO at 0x41/0x43, IRQ 1)
 *
 * PC-98 support
 *   Copyright (c) 2009 TAKEDA, toshiya
 *
 * PC-98 support modernisation
 *   Copyright (c) 2026 Awe Morris
 *
 * This device is derived from the PC-98 model in the QEMU/9821 fork (GPL,
 * by TAKEDA toshiya) and has been reimplemented and restructured for modern
 * QEMU.  Its register-level behaviour was cross-checked against the Neko
 * Project II and NP21W emulators.  The AT-set1 to PC-98 scan-code tables
 * come from that fork.
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, see <http://www.gnu.org/licenses/>.
 */

#include "qemu/osdep.h"
#include "qemu/timer.h"
#include "standard-headers/linux/input-event-codes.h"
#include "hw/core/irq.h"
#include "hw/isa/isa.h"
#include "hw/input/pc98-kbd.h"
#include "hw/input/pc98-kbd-keymap.h"
#include "system/ioport.h"
#include "ui/input.h"
#include "migration/vmstate.h"

bool pc98_kbd_fep_active;
bool pc98_kbd_fep_tracked;

/* Set while a Ctrl+XFER chord has already flipped the tracked state. */
static bool pc98_kbd_fep_latch;

/*
 * Alt has no PC-98 counterpart.  Track it so Alt + the top-left key can
 * stand in for the physical XFER key on host keyboards that do not have a
 * conversion key; Ctrl + the same key remains the FEP mode switch.
 */
static bool pc98_kbd_alt_down;

#define KBD_FIFO_SIZE      256

/* deliver queued bytes ~8 ms apart */
#define KBD_RX_INTERVAL_NS (8 * 1000000LL)

/* 8251 status-register bits returned on the status port (0x43 read). */
enum {
    KST_TXRDY   = 0x01,
    KST_RXRDY   = 0x02,
    KST_TXEMPTY = 0x04,
    KST_PARITY  = 0x08,
    KST_OVERRUN = 0x10,
    KST_FRAMING = 0x20,
    KST_SYNDET  = 0x40,
    KST_DSR     = 0x80,
};

/*
 * The 8251 is programmed through a short state machine on the command port:
 * after a reset it expects a mode byte, then, in synchronous mode, one or two
 * sync characters, after which it runs and further writes are command bytes.
 * Asynchronous mode skips the sync-character phases and runs immediately.
 */
enum {
    CFG_AWAIT_MODE,
    CFG_AWAIT_SYNC_FIRST,
    CFG_AWAIT_SYNC_LAST,
    CFG_RUNNING,
};

/* Lock-key state bits, reported back by the LED read command. */
enum {
    LOCK_NUM  = 0x01,
    LOCK_CAPS = 0x04,
    LOCK_KANA = 0x08,
    LOCK_ALL  = LOCK_NUM | LOCK_CAPS | LOCK_KANA,
};

/*
 * Translation from AT set-1 scan codes to PC-98 key codes.  Both code sets
 * are fixed properties of their respective keyboards, so this table is just
 * the correspondence between the same physical keys.  Entries with no PC-98
 * equivalent hold 0xff.  Japanese 106/109 keys map directly to their PC-98
 * counterparts: Hankaku/Zenkaku (0x29 / 0x76) and Henkan (0x79) -> XFER
 * (0x35), Muhenkan (0x7b) -> NFER (0x51), and the kana keys (0x70, 0x77
 * and 0x78) -> KANA (0x72).  A second table covers the 0xE0-prefixed
 * (extended) set-1
 * codes: cursor keys, the right-hand modifiers and the Japanese conversion
 * keys.
 */
static const uint8_t at_set1_to_pc98[128] = {
    0xff, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06,
    0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0e, 0x0f,
    0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
    0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x74, 0x1d, 0x1e,
    0x1f, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26,
    0x27, 0x35, 0x70, 0x28, 0x29, 0x2a, 0x2b, 0x2c,
    0x2d, 0x2e, 0x2f, 0x30, 0x31, 0x32, 0x70, 0x45,
    0x73, 0x34, 0x71, 0x62, 0x63, 0x64, 0x65, 0x66,
    0x67, 0x68, 0x69, 0x6a, 0x6b, 0xff, 0xff, 0x42,
    0x43, 0x44, 0x40, 0x46, 0x47, 0x48, 0x49, 0x4a,
    0x4b, 0x4c, 0x4e, 0x50, 0xff, 0xff, 0xff, 0x60,
    0x61, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0x72, 0xff, 0xff, 0x33, 0xff, 0xff, 0x35, 0x72,
    0x72, 0x35, 0xff, 0x51, 0xff, 0x0d, 0xff, 0xff,
};

static const uint8_t at_set1_e0_to_pc98[128] = {
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0x1c, 0x74, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0x41, 0xff, 0xff,
    0x72, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x3e,
    0x3a, 0x36, 0xff, 0x3b, 0xff, 0x3c, 0xff, 0x3f,
    0x3d, 0x37, 0x38, 0x39, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
};

struct Pc98KbdState {
    ISADevice parent_obj;

    /* keyboard-side state */
    uint8_t lock_flags;
    uint8_t key_down[128];
    bool host_shift;
    bool guest_shift;
    bool ctrl_down;
    bool pending_valid;
    bool pending_shift;
    uint8_t pending_code;
    uint8_t sent_code[128];

    /* 8251 USART state */
    uint8_t cfg_phase;
    uint8_t status_reg;
    bool rts;
    bool rx_enabled;
    bool tx_enabled;
    uint8_t rx_latch;
    uint8_t fifo[KBD_FIFO_SIZE];
    int fifo_len;
    int fifo_tail;
    int fifo_head;
    uint8_t cmd_bytes[2];
    int cmd_len;

    PortioList portio_list;
    QEMUTimer *rx_timer;
    QemuInputHandlerState *input_handler;
    qemu_irq irq;
};

/* --- keyboard-to-host byte stream --- */

/*
 * Queue one byte to be handed to the host.  Delivery is paced by the receive
 * timer, started here when the FIFO transitions from empty to non-empty, so the
 * guest observes realistic inter-byte gaps rather than a burst.
 */
static void kbd_enqueue(Pc98KbdState *s, uint8_t value)
{
    if (s->fifo_len >= KBD_FIFO_SIZE) {
        return;
    }
    s->fifo[s->fifo_head++ & (KBD_FIFO_SIZE - 1)] = value;
    if (s->fifo_len++ == 0) {
        timer_mod(s->rx_timer,
                  qemu_clock_get_ns(QEMU_CLOCK_VIRTUAL) + KBD_RX_INTERVAL_NS);
    }
}

/*
 * Process a command byte the host wrote to the keyboard.  Two-byte commands
 * latch the opcode and complete on their parameter byte.  Recognised commands
 * are acknowledged with 0xfa (and, for identity queries, followed by their
 * report bytes); anything unknown is rejected with 0xfc.
 */
static void kbd_handle_command(Pc98KbdState *s, uint8_t value)
{
    s->cmd_bytes[s->cmd_len++ & 1] = value;

    switch (s->cmd_bytes[0]) {
    case 0x95:                          /* two-byte configuration commands */
    case 0x9c:
        kbd_enqueue(s, 0xfa);
        if (s->cmd_len == 2) {
            s->cmd_len = 0;
        }
        break;
    case 0x96:                          /* report keyboard identification */
        kbd_enqueue(s, 0xfa);
        kbd_enqueue(s, 0xa0);
        kbd_enqueue(s, 0x85);
        s->cmd_len = 0;
        break;
    case 0x99:
        kbd_enqueue(s, 0xfa);
        kbd_enqueue(s, 0xfb);
        s->cmd_len = 0;
        break;
    case 0x9d:                          /* get or set the lock LEDs */
        kbd_enqueue(s, 0xfa);
        if (s->cmd_len == 2) {
            if (s->cmd_bytes[1] == 0x60) {
                kbd_enqueue(s, 0x70 | (s->lock_flags & LOCK_ALL));
            } else {
                s->lock_flags = value;
            }
            s->cmd_len = 0;
        }
        break;
    case 0x9f:
        kbd_enqueue(s, 0xfa);
        kbd_enqueue(s, 0xa0);
        kbd_enqueue(s, 0x80);
        s->cmd_len = 0;
        break;
    default:
        kbd_enqueue(s, 0xfc);
        s->cmd_len = 0;
        break;
    }
}

/*
 * Force the guest-visible Shift state.  The compatibility BIOS derives its
 * shift byte from the Shift make/break codes, so the US layout can borrow
 * shifted PC-98 keys for characters such as "=" and "+".
 */
static void kbd_set_guest_shift(Pc98KbdState *s, bool on)
{
    if (s->guest_shift == on) {
        return;
    }
    kbd_enqueue(s, on ? 0x70 : 0xf0);
    s->guest_shift = on;
}

/*
 * Ctrl+XFER toggles the FEP.  Remember the new state; the display
 * follows it from the moment the key is pressed.  From the first
 * toggle on, the tracked state is known to match the guest FEP, which
 * the display relies on for FEPs that leave their status row behind
 * when they switch off.
 *
 * Frontends deliver repeated makes while the key is held, so flip
 * only on the first make of a chord.  The latch re-arms when XFER is
 * released (and when Ctrl is released, in the Ctrl branch below), so
 * the next press of the chord flips again.
 */
static void pc98_kbd_note_fep_toggle(Pc98KbdState *s, uint8_t code, bool down)
{
    if (code != 0x35) {
        return;
    }
    if (!down) {
        pc98_kbd_fep_latch = false;
        return;
    }
    if (s->ctrl_down && !pc98_kbd_fep_latch) {
        pc98_kbd_fep_active = !pc98_kbd_fep_active;
        pc98_kbd_fep_tracked = true;
        pc98_kbd_fep_latch = true;
    }
}

static void pc98_kbd_event(DeviceState *dev, QemuConsole *src,
                           QemuInputEvent *evt)
{
    Pc98KbdState *s = PC98_KBD(dev);
    uint16_t set1;
    uint8_t keycode;

    assert(evt->type == INPUT_EVENT_KIND_KEY);

    /* evt->key.key is a Linux keycode; map it to an AT set-1 code first. */
    if (evt->key.key >= qemu_input_map_linux_to_atset1_len) {
        return;
    }
    set1 = qemu_input_map_linux_to_atset1[evt->key.key];
    if (set1 == 0) {
        return;
    }

    /*
     * Shift is tracked here rather than simply forwarding the make/break
     * code: character mapping may need to borrow a shifted PC-98 key for an
     * unshifted host character (US "=") or suppress Shift for a character
     * that is unshifted on PC-98 (US "@").  host_shift is what the user is
     * holding; guest_shift is what the firmware has been told.  They differ
     * only between a synthesised transition and the matching restore.
     */
    if (!(set1 & 0xff00) && (set1 == 0x2a || set1 == 0x36)) {
        s->host_shift = evt->key.down;
        kbd_set_guest_shift(s, s->host_shift);
        s->pending_valid = false;
        return;
    }

    /*
     * Alt has no PC-98 counterpart.  Consume it and remember the state so
     * the top-left key can act as the XFER key on hosts without one.
     */
    if ((!(set1 & 0xff00) && set1 == 0x38) ||
        ((set1 & 0xff00) == 0xe000 && (set1 & 0x7f) == 0x38)) {
        pc98_kbd_alt_down = evt->key.down;
        s->pending_valid = false;
        return;
    }

    /*
     * Remember Ctrl for the Ctrl+XFER exception below.  The Ctrl key itself
     * still goes through the normal physical path, so the firmware sees the
     * usual 74h make/break and keeps its shift-state bit correct.
     *
     * Frontends such as SDL deliver repeated KEYDOWN events while a key is
     * held.  Sending a break/make pair for each repeat makes NECAI redraw
     * its status row repeatedly, which shows up as flicker, so ignore the
     * repeats and keep the make from the first press until the real release.
     */
    if ((!(set1 & 0xff00) && set1 == 0x1d) ||
        ((set1 & 0xff00) == 0xe000 && (set1 & 0x7f) == 0x1d)) {
        if (evt->key.down && s->ctrl_down) {
            return;
        }
        s->ctrl_down = evt->key.down;
        if (!s->ctrl_down) {
            /* The chord is over: re-arm the FEP toggle latch. */
            pc98_kbd_fep_latch = false;
        }
    }
    if (evt->key.down) {
        /*
         * Ctrl+letter shortcuts follow the character the host layout
         * produced, so AZERTY/QWERTZ users get the letter their caps show.
         * The one exception is the top-left key when Ctrl or Alt is held:
         * PC-98 firmware defines Ctrl+XFER (scan code 35h) there and FEPs
         * use it to toggle Japanese input, while Alt stands in for the
         * physical XFER key (conversion / next candidate) on host keyboards
         * that have no conversion key.  Both use the physical mapping
         * instead of the host character.
         */
        bool use_pending = s->pending_valid;

        if ((s->ctrl_down || pc98_kbd_alt_down) &&
            !(set1 & 0xff00) && (set1 & 0x7f) == 0x29) {
            use_pending = false;
        }
        if (use_pending) {
            uint8_t code = s->pending_code;
            bool need = s->pending_shift;

            s->pending_valid = false;
            /*
             * Make the firmware's shift state match the PC-98 key we are
             * about to send, then send that key.  Remember which code was
             * used so the release can send the matching break even when the
             * shifted and unshifted forms live on different PC-98 keys.
             */
            pc98_kbd_note_fep_toggle(s, code, true);
            kbd_set_guest_shift(s, need);
            kbd_enqueue(s, code);
            if (!(set1 & 0xff00)) {
                s->sent_code[set1 & 0x7f] = code;
            }
            return;
        }
    } else {
        s->pending_valid = false;
        if (!(set1 & 0xff00)) {
            uint8_t code = s->sent_code[set1 & 0x7f];

            if (code) {
                /*
                 * Release the key that the character mapping actually sent,
                 * then restore the shift state the user is still holding so
                 * the next key starts from the real state.
                 */
                kbd_enqueue(s, code | 0x80);
                s->sent_code[set1 & 0x7f] = 0;
                kbd_set_guest_shift(s, s->host_shift);
                return;
            }
        }
    }

    if ((set1 & 0xff00) == 0xe000) {
        keycode = at_set1_e0_to_pc98[set1 & 0x7f];
    } else if (set1 < 0x80) {
        keycode = at_set1_to_pc98[set1 & 0x7f];
    } else {
        return;
    }
    if (keycode == 0xff) {
        return;
    }
    pc98_kbd_note_fep_toggle(s, keycode, evt->key.down);

    if (!evt->key.down) {
        if (s->key_down[keycode]) {
            kbd_enqueue(s, keycode | 0x80);         /* break code */
        }
        s->key_down[keycode] = 0;
        return;
    }

    /*
     * CAPS and KANA are locking keys: the physical keyboard toggles them and
     * reports the resulting make or break, rather than a plain make on every
     * press.  All other keys report a make (preceded by a synthetic break if
     * the guest somehow still holds them, guarding against a lost release).
     */
    if (keycode == 0x71) {
        s->lock_flags ^= LOCK_CAPS;
        kbd_enqueue(s, (s->lock_flags & LOCK_CAPS) ? 0x71 : (0x71 | 0x80));
    } else if (keycode == 0x72) {
        s->lock_flags ^= LOCK_KANA;
        kbd_enqueue(s, (s->lock_flags & LOCK_KANA) ? 0x72 : (0x72 | 0x80));
    } else {
        if (s->key_down[keycode]) {
            kbd_enqueue(s, keycode | 0x80);
        }
        kbd_enqueue(s, keycode);
        s->key_down[keycode] = 1;
    }
}

/*
 * Some frontends (SDL) report a key's unshifted character no matter
 * whether Shift is held, unlike frontends that report the produced
 * character (GTK).  When the user is holding Shift, translate such a
 * keysym through the US layout's shifted level first: the SDL keysym
 * namespace itself follows the US layout.  A keysym that already is
 * a shifted character is not in the table's left column, so
 * character-reporting frontends are unaffected.
 */
static uint32_t pc98_kbd_us_shifted(uint32_t keysym)
{
    if (keysym >= 'a' && keysym <= 'z') {
        return keysym - 'a' + 'A';
    }
    switch (keysym) {
    case '1': return '!';
    case '2': return '@';
    case '3': return '#';
    case '4': return '$';
    case '5': return '%';
    case '6': return '^';
    case '7': return '&';
    case '8': return '*';
    case '9': return '(';
    case '0': return ')';
    case '-': return '_';
    case '=': return '+';
    case '[': return '{';
    case ']': return '}';
    case ';': return ':';
    case 0x27: return '"';   /* apostrophe key */
    case ',': return '<';
    case '.': return '>';
    case '/': return '?';
    case 0x60: return '~';   /* grave key */
    case 0x5c: return '|';   /* backslash key */
    }
    return 0;
}

/*
 * The input layer hands us the character the host layout produced (keysym)
 * before the event, while the event itself carries only a physical keycode.
 * Search the PC-98 JIS tables for a key and shift level that produce that
 * character and leave the result for pc98_kbd_event(), which inserts a
 * Shift make/break only when the required level differs from the host's.
 * This adapts to any host layout whose characters exist in JIS; anything
 * else keeps the physical-key fallback.
 *
 * Only frontends that supply keysyms (SDL, GTK, ...) take this path; VNC,
 * curses and HMP sendkey keep the original physical mapping.  Guests that
 * read raw scan codes see the PC-98 key that produces the character rather
 * than the host key position, which is what text input needs but means
 * punctuation can land on a different scan code than the host legend.
 *
 * The tables live in hw/input/pc98-kbd-keymap.h as a copy of the
 * firmware's JIS tables; keep them in sync with roms/pc98bios/bios.S if
 * the firmware tables ever change.
 */
static unsigned int pc98_kbd_keycode_from_keysym(DeviceState *dev,
                                                  uint32_t keysym,
                                                  unsigned int keycode)
{
    Pc98KbdState *s = PC98_KBD(dev);
    uint8_t code;
    bool shift;

    s->pending_valid = false;
    if (keysym == 0xa5) { /* Yen sign on macOS layouts */
        keysym = '\\';
    }
    if (s->host_shift) {
        uint32_t shifted = pc98_kbd_us_shifted(keysym);

        if (shifted && pc98_kbd_char_to_key(shifted, &code, &shift)) {
            s->pending_code = code;
            s->pending_shift = shift;
            s->pending_valid = true;
            return keycode;
        }
    }
    if (pc98_kbd_char_to_key(keysym, &code, &shift)) {
        s->pending_code = code;
        s->pending_shift = shift;
        s->pending_valid = true;
    }
    return keycode;
}

static const QemuInputHandler pc98_kbd_handler = {
    .name  = "pc98-kbd",
    .mask  = INPUT_EVENT_MASK_KEY,
    .event = pc98_kbd_event,
    .keycode_from_keysym = pc98_kbd_keycode_from_keysym,
};

/* --- 8251 USART port interface --- */

static void pc98_kbd_data_write(void *opaque, uint32_t addr, uint32_t value)
{
    Pc98KbdState *s = opaque;

    if (s->status_reg & KST_TXRDY) {
        s->status_reg &= ~KST_TXEMPTY;
        kbd_handle_command(s, value);
    }
}

static uint32_t pc98_kbd_data_read(void *opaque, uint32_t addr)
{
    Pc98KbdState *s = opaque;

    s->status_reg &= ~KST_RXRDY;
    qemu_set_irq(s->irq, 0);
    return s->rx_latch;
}

static void pc98_kbd_ctl_write(void *opaque, uint32_t addr, uint32_t value)
{
    Pc98KbdState *s = opaque;
    bool old_rts = s->rts;

    switch (s->cfg_phase) {
    case CFG_AWAIT_MODE:
        if (value & 0x03) {
            s->cfg_phase = CFG_RUNNING;             /* asynchronous mode */
        } else if (value & 0x80) {
            s->cfg_phase = CFG_AWAIT_SYNC_LAST;     /* sync, single sync char */
        } else {
            s->cfg_phase = CFG_AWAIT_SYNC_FIRST;    /* sync, two sync chars */
        }
        break;
    case CFG_AWAIT_SYNC_FIRST:
        s->cfg_phase = CFG_AWAIT_SYNC_LAST;
        break;
    case CFG_AWAIT_SYNC_LAST:
        s->cfg_phase = CFG_RUNNING;
        break;
    case CFG_RUNNING:
        if (value & 0x40) {                         /* internal reset */
            s->cfg_phase = CFG_AWAIT_MODE;
            break;
        }
        if (value & 0x10) {                         /* clear error flags */
            s->status_reg &= ~(KST_PARITY | KST_OVERRUN | KST_FRAMING);
        }
        s->rts = value & 0x20;
        s->rx_enabled = value & 0x04;
        s->tx_enabled = value & 0x01;
        break;
    }
    /*
     * A reply may have been queued while RTS held the receive line off.
     * The timer then observes RTS and stops without consuming the FIFO.
     * Restart it when the host releases RTS; otherwise that reply remains
     * stuck until some unrelated later command happens to enqueue a byte.
     */
    if (old_rts && !s->rts && s->fifo_len > 0) {
        timer_mod(s->rx_timer,
                  qemu_clock_get_ns(QEMU_CLOCK_VIRTUAL) +
                  KBD_RX_INTERVAL_NS);
    }
}

static uint32_t pc98_kbd_status_read(void *opaque, uint32_t addr)
{
    Pc98KbdState *s = opaque;
    uint8_t value = s->status_reg | KST_DSR;

    if (s->tx_enabled) {
        s->status_reg |= KST_TXEMPTY;
    }
    return value;
}

/*
 * Receive pump: hand the next queued byte to the host if the line is enabled
 * and not held off by RTS.  A byte arriving while the previous one is still
 * unread raises the overrun flag.  While RTS is asserted the pump idles and is
 * restarted when RTS is released (or by a later enqueue).
 */
static void pc98_kbd_rx_tick(void *opaque)
{
    Pc98KbdState *s = opaque;
    uint8_t value;

    if (s->fifo_len == 0 || s->rts) {
        return;
    }

    value = s->fifo[s->fifo_tail++ & (KBD_FIFO_SIZE - 1)];
    s->fifo_len--;

    if (s->rx_enabled) {
        if (s->status_reg & KST_RXRDY) {
            s->status_reg |= KST_OVERRUN;
        } else {
            s->status_reg |= KST_RXRDY;
            s->rx_latch = value;
            qemu_set_irq(s->irq, 1);
        }
    }
    if (s->fifo_len > 0) {
        timer_mod(s->rx_timer,
                  qemu_clock_get_ns(QEMU_CLOCK_VIRTUAL) + KBD_RX_INTERVAL_NS);
    }
}

static const MemoryRegionPortio pc98_kbd_portio[] = {
    { 0x41, 1, 1, .read = pc98_kbd_data_read,   .write = pc98_kbd_data_write },
    { 0x43, 1, 1, .read = pc98_kbd_status_read, .write = pc98_kbd_ctl_write },
    PORTIO_END_OF_LIST(),
};

/* --- QOM device --- */

static void pc98_kbd_reset(DeviceState *dev)
{
    Pc98KbdState *s = PC98_KBD(dev);

    s->lock_flags = 0;
    memset(s->key_down, 0, sizeof(s->key_down));
    s->host_shift = false;
    s->guest_shift = false;
    s->ctrl_down = false;
    pc98_kbd_alt_down = false;
    s->pending_valid = false;
    pc98_kbd_fep_active = false;
    pc98_kbd_fep_tracked = false;
    pc98_kbd_fep_latch = false;
    memset(s->sent_code, 0, sizeof(s->sent_code));

    s->cfg_phase = CFG_AWAIT_MODE;
    s->status_reg = KST_TXRDY | KST_TXEMPTY | KST_DSR;
    s->rts = true;
    s->rx_enabled = false;
    s->tx_enabled = false;
    s->rx_latch = 0xff;
    s->fifo_len = 0;
    s->fifo_tail = 0;
    s->fifo_head = 0;
    s->cmd_len = 0;
    if (s->rx_timer) {
        timer_del(s->rx_timer);
    }
    qemu_set_irq(s->irq, 0);
}

static int pc98_kbd_post_load(void *opaque, int version_id)
{
    Pc98KbdState *s = opaque;

    qemu_set_irq(s->irq, !!(s->status_reg & KST_RXRDY));
    if (s->fifo_len > 0 && !s->rts && !timer_pending(s->rx_timer)) {
        timer_mod(s->rx_timer,
                  qemu_clock_get_ns(QEMU_CLOCK_VIRTUAL) +
                  KBD_RX_INTERVAL_NS);
    }
    return 0;
}

static const VMStateDescription vmstate_pc98_kbd = {
    .name = "pc98-kbd",
    /*
     * Version 2 adds the host-layout character mapping state.  Version 1
     * streams also carry the complete 8251 state, so keep accepting them;
     * the new fields only exist while a keysym-mapped key is in flight and
     * are skipped when loading an older stream.
     */
    .version_id = 2,
    .minimum_version_id = 1,
    .post_load = pc98_kbd_post_load,
    .fields = (const VMStateField[]) {
        VMSTATE_UINT8(lock_flags, Pc98KbdState),
        VMSTATE_UINT8_ARRAY(key_down, Pc98KbdState, 128),
        VMSTATE_BOOL_V(host_shift, Pc98KbdState, 2),
        VMSTATE_BOOL_V(guest_shift, Pc98KbdState, 2),
        VMSTATE_BOOL_V(ctrl_down, Pc98KbdState, 2),
        VMSTATE_BOOL_V(pending_valid, Pc98KbdState, 2),
        VMSTATE_BOOL_V(pending_shift, Pc98KbdState, 2),
        VMSTATE_UINT8_V(pending_code, Pc98KbdState, 2),
        VMSTATE_UINT8_ARRAY_V(sent_code, Pc98KbdState, 128, 2),
        VMSTATE_UINT8(cfg_phase, Pc98KbdState),
        VMSTATE_UINT8(status_reg, Pc98KbdState),
        VMSTATE_BOOL(rts, Pc98KbdState),
        VMSTATE_BOOL(rx_enabled, Pc98KbdState),
        VMSTATE_BOOL(tx_enabled, Pc98KbdState),
        VMSTATE_UINT8(rx_latch, Pc98KbdState),
        VMSTATE_UINT8_ARRAY(fifo, Pc98KbdState, KBD_FIFO_SIZE),
        VMSTATE_INT32(fifo_len, Pc98KbdState),
        VMSTATE_INT32(fifo_tail, Pc98KbdState),
        VMSTATE_INT32(fifo_head, Pc98KbdState),
        VMSTATE_UINT8_ARRAY(cmd_bytes, Pc98KbdState, 2),
        VMSTATE_INT32(cmd_len, Pc98KbdState),
        VMSTATE_TIMER_PTR(rx_timer, Pc98KbdState),
        VMSTATE_END_OF_LIST()
    }
};

static void pc98_kbd_realize(DeviceState *dev, Error **errp)
{
    ISADevice *isadev = ISA_DEVICE(dev);
    Pc98KbdState *s = PC98_KBD(dev);

    isa_register_portio_list(isadev, &s->portio_list, 0,
                             pc98_kbd_portio, s, "pc98-kbd");

    qdev_init_gpio_out(dev, &s->irq, 1);

    s->rx_timer = timer_new_ns(QEMU_CLOCK_VIRTUAL, pc98_kbd_rx_tick, s);
    s->input_handler = qemu_input_handler_register(dev, &pc98_kbd_handler);
}

static void pc98_kbd_class_init(ObjectClass *klass, const void *data)
{
    DeviceClass *dc = DEVICE_CLASS(klass);

    dc->realize = pc98_kbd_realize;
    dc->vmsd = &vmstate_pc98_kbd;
    device_class_set_legacy_reset(dc, pc98_kbd_reset);
    /* Wired by board code (IRQ 1), not user creatable */
    dc->user_creatable = false;
}

static const TypeInfo pc98_kbd_info = {
    .name          = TYPE_PC98_KBD,
    .parent        = TYPE_ISA_DEVICE,
    .instance_size = sizeof(Pc98KbdState),
    .class_init    = pc98_kbd_class_init,
};

static void pc98_kbd_register_types(void)
{
    type_register_static(&pc98_kbd_info);
}

type_init(pc98_kbd_register_types)
