# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Custom QMK firmware keymap for the [Redox rev1](https://github.com/mattdibi/redox-keyboard) split ergonomic keyboard powered by **Elite-Pi (RP2040)** controllers, plus a companion Python host tool for Raw HID communication and desktop integration.

Firmware destination during build: `~/git/qmk_firmware/keyboards/redox/keymaps/sebastiansam55/`.

## IMPORTANT: Do not edit `keymap.c` directly

`keymap.c` is **generated** by `gen_keymap.py` from `keymap.template.c` and gitignored files in `private/` (`private/keycodes.inc`, `private/cases.inc`, `private/totp.inc`) at build time. Direct edits to `keymap.c` will be overwritten whenever `./build.sh` or `gen_keymap.py` runs. Always make keymap changes in `keymap.template.c` (or in `private/` for sensitive personal macros and secrets).

## Build and flash

```bash
# Generate keymap.c, compile, and flash (all in one):
./build.sh

# Compile only (skips flashing to device and espanso restart)
./build.sh -b  # or --build-only

# Update qmk_firmware repository before building
./build.sh -u  # or --update-qmk

# Requires QMK CLI. If missing:
curl -fsSL https://install.qmk.fm | sh
qmk setup
```

`build.sh` executes the following steps:
1. (Optional) Updates the QMK firmware repo if `-u` is provided.
2. Runs `gen_keymap.py` (injects `private/` snippets into `keymap.template.c` → `keymap.c`).
3. Syncs keymap files into `~/git/qmk_firmware/keyboards/redox/keymaps/sebastiansam55/`.
4. Regenerates `autocorrect_data.h` from `autocorrect_dictionary.txt`.
5. Compiles using `qmk compile -kb redox/rev1 -km sebastiansam55 -e CONVERT_TO=elite_pi` (generates `.uf2`).
6. Archives the produced `.uf2` into `archive/`.
7. (Unless `-b`) Waits for the Elite-Pi controller in bootloader mode (`RPI-RP2` drive) and copies the `.uf2` file.
8. (Unless `-b`) Restarts the `espanso` system service.

To enter bootloader mode: tap `QK_BOOT` (on the `_COMBO` layer) or hold the physical BOOT/RESET button on the controller while plugging in USB.

To regenerate only the autocorrect header without compiling:
```bash
cd ~/git/qmk_firmware
qmk generate-autocorrect-data -kb redox/rev1 -km sebastiansam55 \
  keyboards/redox/keymaps/sebastiansam55/autocorrect_dictionary.txt \
  > keyboards/redox/keymaps/sebastiansam55/autocorrect_data.h
```

For debug console output: `CONSOLE_ENABLE = yes` in `rules.mk`, then run `qmk console`.

## Host tool (`qmk_hid_tool.py`)

Requires: `pip install hidapi`

```bash
python qmk_hid_tool.py --list-devices
python qmk_hid_tool.py --vid 0xXXXX --pid 0xXXXX ping
python qmk_hid_tool.py --vid 0xXXXX --pid 0xXXXX echo "hello"
python qmk_hid_tool.py --vid 0xXXXX --pid 0xXXXX raw 01 02 03
python qmk_hid_tool.py --vid 0xXXXX --pid 0xXXXX type-clipboard [--text "..."] [--delay MS]
python qmk_hid_tool.py --vid 0xXXXX --pid 0xXXXX listen   # daemon mode
```

`listen` daemon options:
- `--config PATH`: Button action config JSON (default: `~/.config/qmk_buttons.json`).
- `--on-disconnect CMD`: Shell command to run when the keyboard disconnects.
- `--on-reconnect CMD`: Shell command to run when the keyboard reconnects (e.g. restart espanso).
- Auto-reconnects on USB disconnect/reconnect.

Can be run as a systemd user service via `qmk-hid-clipboard.service`.

## Architecture & Codebase

### Firmware Files (C)

- **`keymap.template.c`** — Public keymap template containing layer matrices, custom keycodes, leader key rules, tap dance definitions, and `// %%PRIVATE_KEYCODES%%` / `// %%PRIVATE_CASES%%` injection points.
- **`gen_keymap.py`** — Replaces markers in `keymap.template.c` with private snippets from `private/` to create `keymap.c`.
- **`hid_clipboard.c` / `hid_clipboard.h`** — Standalone Raw HID subsystem. Handles:
  - Clipboard injection typing (`TYPCLIP` / `0x03` / `0x04`).
  - Button press events (`0x05`, 16-bit button IDs, up to `KC_HID_BTN_64` predefined).
  - Button hold repeat (`HID_BTN_REPEAT_MASK` in `config.h`, timer-driven in `housekeeping_task_hid_clipboard`).
  - Time synchronization (`0x06`, tracking Unix timestamp globally).
- **`totp.c` / `totp.h`** — Standalone lightweight HMAC-SHA1 and Base32 decoding for native TOTP generation.
- **`config.h`** — Configuration flags:
  - `TAPPING_TERM` (400ms)
  - `LEADER_TIMEOUT` (400ms), `LEADER_PER_KEY_TIMING`
  - `MASTER_RIGHT` (right half is the USB master; `EE_HANDS` and `SPLIT_USB_DETECT` are commented out)
  - `HID_BTN_REPEAT_MASK` (buttons 32–35 repeat while held)
  - Audio & startup song: `STARTUP_SONG SONG(E1M1_DOOM)`, `AUDIO_CLICKY`, pin 12 PWM
- **`halconf.h` / `mcuconf.h`** — RP2040 ChibiOS / HAL hardware configurations for Elite-Pi.
- **`rules.mk`** — Feature flags enabled:
  - `RAW_ENABLE`, `AUTOCORRECT_ENABLE`, `DYNAMIC_MACRO_ENABLE`
  - `DIGITIZER_ENABLE`, `PROGRAMMABLE_BUTTON_ENABLE`
  - `CONSOLE_ENABLE`, `TAP_DANCE_ENABLE`, `WPM_ENABLE`
  - `AUDIO_ENABLE` (`pwm_hardware`), `MUSIC_ENABLE`
  - `LEADER_ENABLE`, `OS_DETECTION_ENABLE`
  - `CONVERT_TO = elite_pi`
- **`user_song_list.h`** — 33 chiptune songs cycled with `SONG_NEXT`.
- **`autocorrect_dictionary.txt`** — Source typo-correction dictionary compiled to `autocorrect_data.h`.

### Host Scripts (`scripts/`)

- **`scripts/send_keys.py`** — Injects keys or chords via Linux `uinput`. Supports `KEY_*` and `BTN_*` symbols, modifier chords (`ctrl+alt+t`, `super+l`), and `--type-string`.
- **`scripts/type_text.py`** — Types string arguments via `send_keys.py --type-string`.
- **`scripts/paste_text.py`** — Copies input to Wayland clipboard (`wl-copy`) and injects `Ctrl+V` via uinput.

### Layers

| Layer | Trigger | Purpose |
|-------|---------|---------|
| `_DVORAK` | default | Base Dvorak layout with `TD(TD_ESC)`, `QK_LEAD`, thumb modifiers/nav |
| `_SYMB` | `SYM_L` (both sides) | F1–F12 function keys |
| `_COMBO` | `KC_CMB` (left outer thumb) | F-keys, monitor warps (`WRP_*`), corner warps (Shift+`WRP_*`), `AC_TOGG`, `QK_BOOT`, clipboard history (`CB_PRV`/`CB_NXT`), cut/copy/paste, `COPYLINE`, mouse keys & scroll, `MO(_CMB_GUI)` |
| `_FN1` | `OSL(_FN1)` (left inner thumb) | Selection wrapping (`WRAP*`), case transforms (`CASE_UP`/`CASE_LO`/`CASE_SN`), `PB_1`/`PB_2`, screenshot (`ASHOT`), mic mute (`MIC_TOG`), center warp (`WARP_CTR`), `KC_APP`, `TYPCLIP` |
| `_FN2` | `OSL(_FN2)` (right inner thumb) | Quick HID actions (`CB_PRV`/`CB_NXT`, `MIC_TOG`, `ASHOT`, `ESHOT`, `HID_PLY`, `CASE_*`), song cycling (`SONG_NEXT`), `CK_TOGG`, `MU_TOGG`, `PRINT_WPM` |
| `_ADJUST` | `KC_ADEN` / `KC_ADLBR` (`LT(_ADJUST, KC_END/KC_LBRC)`) | Private macros (`WINTEMP`, `WINLOCAL`, `WORK1`, `WORK2`, `VM`, `CALENDLY`, `DOMPWD`, etc.), dynamic macros (`DM_*`), OS-aware media keys |
| `_CMB_GUI` | `MO(_CMB_GUI)` (from `_COMBO` layer, left pinky/super) | Monitor focus/warp (`HIDB_21`–`HIDB_30`), Google Chat (`HIDB_31`), repeating relative mouse movement (`HIDB_32`–`HIDB_35`) |

### HID Protocol (`hid_clipboard.c` / `qmk_hid_tool.py`)

All packets are 32 bytes (`RAW_EPSIZE`):
- `0x01`: Ping
- `0x02`: Echo payload
- `0x03`: Clipboard chunk transfer (host → keyboard) & ACK (keyboard → host):
  - **Buffered mode** (`total_chunks > 0`, text ≤ 504 bytes): chunks buffered on keyboard, typed all at once after final chunk.
  - **Streaming mode** (`total_chunks = 0`, text > 504 bytes): host sends one chunk at a time; keyboard sends deferred ACK after typing chunk (natural back-pressure).
- `0x04`: Clipboard request (keyboard → host, sent by `TYPCLIP`).
- `0x05`: Button press (keyboard → host):
  - `pkt[1]` = button ID low byte (`btn_id & 0xFF`, 1-based uint16)
  - `pkt[2]` = button ID high byte (`btn_id >> 8`)
  - Supports button repeat for IDs set in `HID_BTN_REPEAT_MASK`.
  - Daemon executes configured action in `~/.config/qmk_buttons.json`:
    - `"shell"`: executes shell command.
    - `"case-transform"`: transforms clipboard text (`"upper"`, `"lower"`, `"sentence"`) and streams result back as `0x03` keystrokes.
- `0x06`: Time sync (host → keyboard):
  - Daemon sends this packet every 10 seconds.
  - Contains a 32-bit Unix epoch time allowing the keyboard to maintain time awareness.

### Custom Features & Keycodes

- **Native TOTP Generator**: `KC_TOTP`. Relies on the host daemon providing time sync over `0x06` packet. The keyboard tracks the Unix epoch locally with `timer_elapsed32()`. Pressing `KC_TOTP` enters an unlock mode where keystrokes are intercepted. You type the Slot ID (e.g. `1`), then the PIN, then Enter. The firmware decrypts the corresponding Base32 secret using RC4, generates the 6-digit TOTP string, types it out, and immediately wipes the RAM. Use `scripts/encrypt_totp.py` to securely encrypt your secrets.
- **Selection Wrapping**: `WRAPQU` (`''`/`""`), `WRAPBRF` (`[]`/`{}`), `WRAPPR` (`()`), `WRAPTK` (`` ` ``), `WRAPAG` (`<>`). Copies selection, types opening delimiter, pastes, types closing delimiter, plays chime.
- **OS-Aware Media**: `MPLY_OS`, `MPRV_OS`, `MNXT_OS`, `VOLD_OS`, `VOLU_OS`. Sends HID daemon buttons (`HID_PLY`, `HID_PRV`, `HID_NXT`, `HID_VLD`, `HID_VLU`) on Linux; sends standard media keycodes (`KC_MPLY`, etc.) on Windows/other OSes.
- **Screen Warps & Mouse Control**:
  - `WARP_CTR`: sets digitizer to screen center (0.5, 0.5) with Sonic ring sound.
  - `WRP_4K`, `WRP_14`, `WRP_11A`, `WRP_11B`: monitor centers (buttons 11–14).
  - Shift + `WRP_*`: corner warps `WRC_TL`, `WRC_TR`, `WRC_BL`, `WRC_BR` (buttons 15–18).
  - `HIDB_32`–`HIDB_35`: relative mouse movement (left, down, up, right) on `_CMB_GUI`, auto-repeats when held.
- **Screenshot Keys**: `ASHOT` (`HIDB_4`, area screenshot), `ESHOT` (`HIDB_36`, edit last screenshot).
- **Leader Key (`QK_LEAD` on `_DVORAK`)**:
  - Git: `g s` (status), `g a` (add -p), `g c` (commit), `g d` (diff), `g p` (push), `g l` (log), `g b` (branch), `g z` (stash), `g r` (rebase -i HEAD~).
  - Shell: `l s` (`ls -la`), `m k` (`make`), `c d` (`cd ../`), `c d [1-5]` (`cd ../` up to 5 levels).
- **Audio & Chiptunes**: 33 songs in `user_song_list.h` cycled via `SONG_NEXT`. Audio clicky toggled via `CK_TOGG`.
- **Private Macros & Secrets**: Defined in `private/keycodes.inc`, `private/cases.inc`, and `private/totp.inc`, injected by `gen_keymap.py`.

