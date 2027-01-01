# iDeal LED Pixel Strings & Trees

> **Status**: In Progress
> **Protocol**: BLE
> **Manufacturer**: Heaton OEM (app `com.tech.idealled`)
> **Manufacturer Status**: Active

## Overview

iDeal LED is the companion app for a family of Heaton-OEM addressable RGB products — pixel
strings, curtain/waterfall lights and pixel trees (firmware product codes TR21xx/TR22xx/TR23xx).
The app also covers ice-bar, railing and RGB lamps.
Everything the app does to the lights is local BLE; the vendor cloud only feeds the app's
firmware check and pattern library, so the hardware is fully usable without it.

The protocol belongs to the same OEM family as [Magic Display](magic-display.md) and
[Shining Glasses](shining-glasses.md): 16-byte `[length][ASCII opcode]` command blocks,
AES-128-ECB encrypted with a static, publicly documented key, written to the
`d44bc439-…-1296xx` characteristics. This branch of the family runs on a JieLi control chip
and speaks string/tree opcodes (SGLS/MULT/DOOD) rather than panel opcodes.
[iDotMatrix](idotmatrix.md) is a sibling by vendor ecosystem only — its wire protocol differs.

Two open-source projects independently implement this protocol:
[`8none1/idealLED`](https://github.com/8none1/idealLED) (which published the AES key and
ships HCI captures) and [`koying/ha_ideal_led_ble`](https://github.com/koying/ha_ideal_led_ble).

!!! warning "Brick hazard"
    The `8none1/idealLED` author [bricked one set of
    lights](https://www.whizzy.org/2023-12-14-bricked-xmas/) by sending out-of-family bytes
    during development. Stick to the documented opcode set; do not fuzz these devices.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | TR2107R (pixel tree), TR2110R (curtain), TR2202R (25-lamp string), others |
| Chipset | JieLi (JL; OTA via jl_bt_ota SDK, `.ufw` firmware container) |
| Radio | BLE |
| Pairing | None — no bonding, no auth |
| App | iDeal LED (`com.tech.idealled`, analyzed v3.0.4); Google Play now carries "ideal LED+" (`com.winkison.ledlight`), not examined. Publisher: Winkison Company Limited, Hong Kong |
| FCC ID | `2A5NB-HCL-001`, as printed in the vendor's curtain and string manuals (grant not checked) |
| In the box | Curtains and strings ship with a wireless remote; up to 3 curtains can join as one screen |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Setup AP / advertised name | BLE name prefix `IDL` (curtains) or `ISP-` (strings) |
| Passphrase protection | not_applicable |
| Confidence | medium (vendor-app analysis + open-source corroboration; not run in-repo) |

There is no provisioning: power the device, scan, connect, write. Commands are encrypted with
a fixed public key, so no key exchange is needed either.

**Factory reset**: there is no credential state to clear. Power-cycling drops the current
connection — the actual remedy for the common failure mode, which is the device already being
connected to another central (one link at a time).

**Rebinding to a new network**: not applicable — no network. Switching controllers is just
connecting from the new one. If the old controller was a phone, also remove the device from
the OS Bluetooth list so a cached bond doesn't keep reclaiming the link. After a firmware OTA
the last hex digit of the device's BLE address may differ — rescan rather than reusing the old
address.

## Protocol Summary

Reverse engineered from the vendor app and corroborated by
[`8none1/idealLED`](https://github.com/8none1/idealLED) (HCI captures + working client).

### BLE Services

| UUID | Name | Properties | Description |
|------|------|------------|-------------|
| `0000fff0-0000-1000-8000-00805f9b34fb` | Control service | — | Primary service; the scanner gate |
| `d44bc439-abfd-45a2-b575-925416129600` | Command | write | Encrypted 16-byte command blocks |
| `d44bc439-abfd-45a2-b575-925416129601` | Notification | notify | Encrypted acks (decrypt → ASCII) |
| `d44bc439-abfd-45a2-b575-925416129602` | Unknown | read | Undecoded; present on curtains, absent on strings |
| `d44bc439-abfd-45a2-b575-92541612960a` | Bulk data | write | Fragmented multicolor/doodle/image payloads; multicolor lists are unencrypted |
| `d44bc439-abfd-45a2-b575-92541612960b` | Auxiliary | write | Bound by the app; role not pinned down |
| `0000ae00-…` / `…ae01` / `…ae02` | JieLi OTA | write/notify | Standard JieLi RCSP OTA, `.ufw` images |

### Discovery

- Advertised name prefix `IDL` or `ISP-`; the dependable signal is the `0xFFF0` service UUID.
- Manufacturer advertisement (AD type 0xFF) starts with `54 52 00 61` ("TR" + `0x0061`).
  Counting the 0xFF type byte as index 0: byte 5 = device type, byte 6 = device group id,
  byte 7 = vendor/device id, byte 10 = pid, bytes 11–12 = lamp count and 13–14 = lamp number
  (both uint16 **big-endian**). The short curtain form ends at byte 10.
- Device types: `0x0D` tree, `0x0E` curtain, `0x0F` 25-lamp string, `0x10`/`0x11` smart strings,
  `0x12` ice bar, `0x13` railing lamp, `0x14` RGB lamp.
- Some lights advertise as `IDL` or `ISP` but speak a **different** protocol (8none1), while
  other `ISP-` units speak exactly this one — confirm the service and characteristics, not the
  name, before driving.

### Command Framing

Every command is a 16-byte block, AES-128-ECB encrypted (single block, no IV) with the static
family key published by `8none1/idealLED`:

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 1 | Payload length (count of meaningful bytes that follow) |
| 1 | 2–9 | ASCII opcode + parameter bytes |
| rest | — | Zero padding |

### Commands (plaintext, before encryption)

| Opcode | Parameters | Description |
|--------|------------|-------------|
| `TURN` | 1B (01/00) | Power on/off for strings, ice bars and railing lamps |
| `LEDON` / `LEDOFF` | — (length byte 6 for both) | Power on/off for curtains and trees |
| `LIGHT` | 1B | Brightness |
| `COLO` | 3B **G,R,B** (note order) | Solid color; seen only on curtains |
| `MODE` / `DIRECT` | 1B | Mode / effect-mode select |
| `SPEED` | 1B | Effect speed |
| `SGLS` | index, !reverse, 100, speed, R1,G1,B1, R2,G2,B2, saturation | Built-in effect on strings, and their solid colour (index 0, order **R,G,B**); ack `SGLSOK` |
| `MULT` | model−10, !reverse, 100, speed, colorCount, saturation | Multicolor header; acked `MULTOK`; RGB triplets follow fragmented on the bulk channel, acked `MULTCPOK` (`MULTREOK` = resend) |
| `DOOD` | 2B index, mode, speed, R, G, B | Doodle/freehand pixel; completion `DOOTCP` |
| `SMVE` | `SMVEW 01` | Enter DIY mode |
| `ANIM` / `IMAG` | 1B index | Built-in animation/image select |
| `BEGU` / `PLAY` / `PLACP` / `MANCP` | 1B / — | Upload begin / play / transfer-complete markers |
| `CT` | mode, unit count, unit index, lamp number, lamp counts | Final post-connect step for strings; ack `CONNECTOK` |
| `CONNECT` | 7B | Longer form of `CT` for older strings |
| `TIME` / `VE` | clock / 00 or 01 | Set clock / read board and firmware version (replies `V0…` / `V1…`) |
| `CHECKLINE` | 00/01 | Link check |
| `CONFIRM` | 2B ASCII (`G`=0x47, `B`=0x42, `R`=0x52) | RGB channel-order confirm |
| `LAMPQ` | — | Lamp-count query; reply `LAMPNMAX`+val or `LAMPNCANNOT` |
| `LEDS` / `LEDFIRST` / `LEDSECOND` | 1B / — | LED-count and daisy-chain config |

Bulk payloads fragment as `[chunk_len+1][frame_index][data…]` — 96-byte chunks with a
negotiated MTU, else 18, zero-padded to full size. Multicolor lists are sent unencrypted.

After connecting, the app sends a string `TIME`, `VE 00`, `VE 01`, `CT`, and a curtain `LEDS`,
`TIME`, `STSC`, `STIN`. The exact bytes are in the spec under `protocol_details.post_connect`.

The **RGB lamp** does not take `TURN`, `COLO` or `SGLS`. It uses binary frames
(`[len] 52 00 61 <cmd> 01 …`) for power, effects and version, and answers version query
`03 52 00 61 82 01` on the notify characteristic.

Device replies arrive encrypted on the notify characteristic; after decryption they are
plaintext ASCII: `MULTOK`, `MULTCPOK`, `MULTREOK`, `SGLSOK`, `PLACPOK`, `PLAREOK`,
`LAMPNMAX`+value, `LAMPNCANNOT`, `ERROR`, `TURNOK`, `CONNECTOK`.

### OTA

Standard JieLi BLE OTA (service `0xAE00`, write `0xAE01`, notify `0xAE02`), firmware in the
JieLi `.ufw` container. The app bundles 14 product-keyed images and checks for updates via
`POST https://api.e-toys.cn/api/getFirmwareInfo`.

## Open Questions

- Whether a unit ignores commands when the post-connect sequence is skipped.
- Whether image and doodle data on the bulk channel (`…960a`) are raw like multicolor lists, or
  ECB-encrypted as on the sibling [Magic Display](magic-display.md).
- What characteristic `…9602` returns.
- `SCHD` schedule layout, `MIC` music mode, `CAMERA` capture, and the `DEN`/`LEWPT` opcodes.
- Whether notify replies longer than 16 bytes are multi-block ECB.

## Tools Used

- [x] Static analysis of the vendor app (jadx)
- [x] Community open-source implementations (`8none1/idealLED`, `koying/ha_ideal_led_ble`)
- [x] Third-party HCI captures of real units (`8none1/idealLED` and its issues 7, 10, 31, 32)
- [ ] Live BLE capture by this project against hardware (open)

## References

- [`8none1/idealLED` — key publication, HCI captures, protocol notes, HA integration](https://github.com/8none1/idealLED)
- [`koying/ha_ideal_led_ble` — second HA integration](https://github.com/koying/ha_ideal_led_ble)
- [Bricked-lights writeup](https://www.whizzy.org/2023-12-14-bricked-xmas/)
- [iDeal LED on Google Play](https://play.google.com/store/apps/details?id=com.tech.idealled)
- Sibling pages: [Magic Display](magic-display.md), [Shining Glasses](shining-glasses.md), [iDotMatrix](idotmatrix.md)
