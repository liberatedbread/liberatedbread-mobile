# Shining Mask

> **Status**: Complete
> **Protocol**: BLE
> **Manufacturer**: Shenzhen Shining Bright Technology
> **Manufacturer Status**: Unsupported

## Overview

RGB LED face mask with 2074 LEDs in a 46x58 irregular layout. Protocol uses AES-128 ECB encryption with a fixed key. No authentication -- anyone in BLE range can control the mask.

## Hardware

| Property | Value |
|----------|-------|
| LED Count | 2074 RGB LEDs (2121 package) |
| Display | 46 x 58 pixel grid; not every position has an LED. Text bitmaps are 16 pixels tall |
| Chipset | Unknown |
| Radio | BLE |
| FCC ID | 2AOLN-16 |

## Protocol Summary

### BLE Characteristics

| UUID | Name | Properties | Encrypted |
|------|------|------------|-----------|
| `d44bc439-abfd-45a2-b575-925416129600` | Command | Write | Yes (AES-128 ECB) |
| `d44bc439-abfd-45a2-b575-925416129601` | Notification | Notify | Yes (AES-128 ECB) |
| `d44bc439-abfd-45a2-b575-92541612960a` | Image Upload | Write | No (raw bytes) |
| `d44bc439-abfd-45a2-b575-92541612960b` | Audio Visualizer | Write | Yes (AES-128 ECB) |

Scan filter service UUID: `0000fff0-0000-1000-8000-00805f9b34fb`

### Commands (pre-encryption, padded to 16 bytes)

Format: `[length] [ASCII command name] [arguments...] [padding]`

| Command | Plaintext | Description |
|---------|-----------|-------------|
| LIGHT | `06 4C494748 54 VV` | Set brightness (0x00-0xFF) |
| MODE | `05 4D4F4445 VV` | 0=off, 1=steady, 2=blink, 3=scroll R-L, 4=scroll L-R |
| SPEED | `06 53504545 44 VV` | Set animation speed |
| IMAG | `05 494D4147 VV` | Show built-in image (0x00-0x69) |
| ANIM | `05 414E494D VV` | Play built-in animation (0x00-0x45) |
| FC | `06 4643 01 RR GG BB` | Set foreground color (R,G,B order) |
| BC | `06 4243 01 RR GG BB` | Set background color (R,G,B order) |

### Image Upload Protocol

1. Send the `DATS` command (encrypted), numbers big-endian:
    - Text: `09 "DATS" [total size u16] [bitmap size u16] 00`
    - Image: `09 "DATS" [total size u16] [image index u16] 01`
2. Receive `DATSOK` notification
3. Send data packets to Image Upload characteristic (unencrypted, max 100 bytes: `[len][counter][data...]`; `len` counts the counter byte, so 98 data bytes give `63`)
4. Receive `REOK` per packet
5. Send the `DATCP` command (encrypted): `05 "DATCP"` for text, `09 "DATCP" [Unix seconds u32]` for an image
6. Receive `DATCPOK`

### Text Encoding

The whole bitmap comes first, 2 bytes per 16-pixel column with the top row in the most significant bit of the first byte. Then come 3 bytes (`[R] [G] [B]`) per column. Colour is per-column, not per-pixel, and the two parts are not interleaved.

### Image Encoding

8004 bytes: `[R] [G] [B]` per pixel, column by column, 46 columns of 58 rows.

### Audio Visualizer

Each write is one encrypted 16-byte frame: `0F [mode 0-4] [level bytes]`, with two 4-bit bar levels per byte, high nibble first. The app fills 12 level bytes and leaves the last two at zero.

## Tools Used

- [x] Community open-source implementations

## References

- [GoneUp/mask-go](https://github.com/GoneUp/mask-go)
- [Bishop Fox blog](https://bishopfox.com/blog/invasion-of-the-face-changers-halloween-hijinks-with-bluetooth-led-masks)
- [BishopFox/shining-mask](https://github.com/BishopFox/shining-mask)
- [BrickCraftDream/Shining-Mask-stuff](https://github.com/BrickCraftDream/Shining-Mask-stuff)

## Contributors

- @GoneUp -- Golang implementation
- Bishop Fox -- security research
- @shawnrancatore -- CircuitPython implementation
