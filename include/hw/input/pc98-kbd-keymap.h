/*
 * PC-98 JIS keyboard character map
 *
 * A small copy of the firmware's ASCII and shifted tables plus the lookup
 * used by the keyboard device.  Keeping it in a header lets both the
 * device and the qtests share the exact same data without a new build
 * target.
 *
 * Copyright (c) 2026 Awe Morris
 *
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

#ifndef HW_INPUT_PC98_KBD_KEYMAP_H
#define HW_INPUT_PC98_KBD_KEYMAP_H

#include <stdbool.h>
#include <stdint.h>

/* Both tables are indexed by PC-98 scan code 00h..34h. */
#define PC98_JIS_TABLE_SIZE 0x35

/* Unshifted characters, matching roms/pc98bios/bios.S ascii_table. */
static const uint8_t pc98_jis_ascii[PC98_JIS_TABLE_SIZE] = {
    0x1b, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0x2d,
    0x5e, 0x5c, 0x08, 0x09, 0x71, 0x77, 0x65, 0x72, 0x74, 0x79, 0x75, 0x69,
    0x6f, 0x70, 0x40, 0x5b, 0x0d, 0x61, 0x73, 0x64, 0x66, 0x67, 0x68, 0x6a,
    0x6b, 0x6c, 0x3b, 0x3a, 0x5d, 0x7a, 0x78, 0x63, 0x76, 0x62, 0x6e, 0x6d,
    0x2c, 0x2e, 0x2f, 0x00, 0x20,
};

/* Shifted characters, matching roms/pc98bios/bios.S shift_table. */
static const uint8_t pc98_jis_shift[PC98_JIS_TABLE_SIZE] = {
    0x1b, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x30, 0x3d,
    0x60, 0x7c, 0x08, 0x09, 0x51, 0x57, 0x45, 0x52, 0x54, 0x59, 0x55, 0x49,
    0x4f, 0x50, 0x7e, 0x7b, 0x0d, 0x41, 0x53, 0x44, 0x46, 0x47, 0x48, 0x4a,
    0x4b, 0x4c, 0x2b, 0x2a, 0x7d, 0x5a, 0x58, 0x43, 0x56, 0x42, 0x4e, 0x4d,
    0x3c, 0x3e, 0x3f, 0x5f, 0x20,
};

/*
 * Find a PC-98 scan code and shift level that produce the given character.
 * The unshifted table is searched first so characters available both ways
 * (for example '0' and space) do not cause a needless Shift transition.
 * Returns false for control characters and characters not present in JIS;
 * the caller then keeps the physical-key mapping.
 */
static inline bool pc98_kbd_char_to_key(uint32_t keysym, uint8_t *code,
                                        bool *shift)
{
    int i;

    if (keysym < 0x20 || keysym >= 0x7f) {
        return false;
    }
    for (i = 0; i < PC98_JIS_TABLE_SIZE; i++) {
        if (pc98_jis_ascii[i] == keysym) {
            *code = i;
            *shift = false;
            return true;
        }
    }
    for (i = 0; i < PC98_JIS_TABLE_SIZE; i++) {
        if (pc98_jis_shift[i] == keysym) {
            *code = i;
            *shift = true;
            return true;
        }
    }
    return false;
}

#endif /* HW_INPUT_PC98_KBD_KEYMAP_H */
