# Shining Glasses

> **Status**: Complete
> **Protocol**: BLE
> **Manufacturer**: Shenzhen Shining Bright Technology (cdbwsoft/icwork)
> **Manufacturer Status**: Active

## Overview

Bluetooth-controlled LED glasses. Uses the same protocol family as [Shining Mask](shining-mask.md) — same UUIDs, AES encryption, ASCII-based 16-byte command format, and DATS/DATCP data transfer handshake. The picture layout differs, and music levels are written to `...9601` here but to `...960b` on the mask. Both products share the `com.cdbwsoft.library.ble` SDK.

## Hardware

| Property | Value |
|----------|-------|
| Display | LED matrix, 36 columns x 12 rows (432 RGB LEDs) |
| Chipset | Panchip |
| Radio | BLE |
| FCC ID | 2AOLNSL-004 (model SL-004), 2AOLNSL-012 (model SL-012) |

## Protocol Summary

### BLE Services

| UUID | Name |
|------|------|
| `0000fff0-0000-1000-8000-00805f9b34fb` | Primary service holding the four characteristics below. The app does not scan for it |
| `0000fd00-0000-1000-8000-00805f9b34fb` | Panchip firmware update service |

### Characteristics

| UUID | Name | Properties | Purpose |
|------|------|------------|---------|
| `d44bc439-abfd-45a2-b575-925416129600` | Command (WRITE1) | Write | AES-encrypted 16-byte commands |
| `d44bc439-abfd-45a2-b575-925416129601` | Notification | Notify, Write | Encrypted device replies (DATSOK, REOK, DATCPOK, MANYOK, MANCPOK, ERROR); the app also writes encrypted music rhythm frames here |
| `d44bc439-abfd-45a2-b575-92541612960a` | Image Upload (WRITE2) | Write | Bulk data frames (text bitmaps, images), not encrypted |
| `d44bc439-abfd-45a2-b575-92541612960b` | DIY Realtime (WRITE3) | Write | Live pixel drawing, not encrypted |

### Encryption

- **Algorithm**: AES-128 (native `libAES.so`, `keyExpansionDefault()`)
- **Mode**: ECB, fixed default key baked into native library
- **Block size**: 16 bytes (all commands are exactly 16 bytes)
- **Padding**: any bytes. The first byte gives the length and the rest is ignored. The vendor app sends random bytes, or zeros on DATS, DATCP, MANY and MANCPOK
- **Key**: Same as Shining Mask (see [GoneUp/mask-go](https://github.com/GoneUp/mask-go) for published key)

### Device Discovery

Devices are identified by **manufacturer-specific advertising data**, not by name prefix:

- AD type `0xFF`, payload starts with `{0x54, 0x52, 0x00, 0x41}` ("TR" + 0x0041)

### Commands

See the spec for the full command table. Key commands:

| Command | Plaintext bytes | Description |
|---------|----------------|-------------|
| Set brightness | `[0x06, 'L','I',0x47,0x48,'T', level]` | Set LED brightness |
| Set speed | `[0x06, 'S','P','E','E',0x44, speed]` | Set scroll/animation speed |
| Select animation | `[0x05, 'A','N','I','M', index]` | Play built-in animation (0-21) |
| Select image | `[0x05, 'I','M','A','G', index]` | Show built-in image (0-19) |
| Set FG color | `[0x06, 'F','C', flag, R, G, B]` | Set text foreground color |
| Set BG color | `[0x06, 'B','C', flag, R, G, B]` | Set text background color |
| Enter DIY mode | `[0x06, 'S','M','V','E','W', 1]` | Single-frame DIY drawing |
| Exit DIY (save) | `[0x06, 'S','M','V','E','W', 2]` | Save and exit DIY |
| Play DIY | `[0x04, 'P','L','A','Y']` | Play saved DIY animation |

### Data Transfer Protocol

1. **DATS** → device on WRITE1: `[0x09, 0x44,'A','T','S', total_hi, total_lo, mask_hi, mask_lo, type]` (type 1 = image, 0 = text)
2. Device responds **DATSOK** on notify
3. Send data frames on WRITE2: `[payload_len+1, frame_index, ...data]` (18 or 98 bytes per frame)
4. Device responds **REOK** per frame; wait for it before sending the next
5. **DATCP** → device on WRITE1: `[0x05, 0x44,'A','T','C','P']`
6. Device responds **DATCPOK**

A picture is 1368 bytes: a 72-byte mask (36 columns x 2 bytes, top row in the
highest bit), then R, G, B for every pixel, column by column.

For an animation, send `[0x06, 'M','A','N','Y', frame_count, 1]` and wait for
**MANYOK**, upload each frame as above, then send
`[0x07, 'M','A','N','C','P','O','K']` and wait for **MANCPOK**.

## Tools Used

- [x] APK decompilation (jadx) -- same protocol family as Shining Mask
- [ ] HCI snoop capture by this project (pending; [Jhan-vasquez-dev/shining-glasses](https://github.com/Jhan-vasquez-dev/shining-glasses) has published captures)

## References

- [Google Play: Shining Glasses](https://play.google.com/store/apps/details?id=com.icwork.shiningglass)
- [GoneUp/mask-go](https://github.com/GoneUp/mask-go) (Shining Mask RE -- same protocol family)
- [gsuberland/ChemionHacking](https://github.com/gsuberland/ChemionHacking) (analogous LED glasses RE)

## Contributors

- APK static analysis (jadx decompilation)
