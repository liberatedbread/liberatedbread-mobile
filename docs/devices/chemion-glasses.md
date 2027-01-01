# CHEMION LED Glasses / CHEMION HAT

> **Status**: In Progress
> **Protocol**: BLE
> **Manufacturer**: CHEMION (glasses made by Funiot, Inc.; companion app by Neofect)
> **Manufacturer Status**: Unsupported

## Overview

CHEMION glasses are sunglasses with a 9×24 LED matrix across the front; the CHEMION
HAT is a cap with a 12×32 colour LED matrix. Both are driven from the CHEMION phone app
(Android package `com.neofect.chemion`), which doubles as a design tool and a storefront
for downloadable content packs. The store and login live in the vendor cloud — **the
control protocol does not**. Everything the app does to the device is one BLE frame
protocol, fully mapped here from the app (v3.0.5) and cross-checked against public 2015
reverse engineering ([gsuberland/ChemionHacking](https://github.com/gsuberland/ChemionHacking)).
That earlier work left the packet checksum unsolved; it is a plain XOR over the payload
bytes.

A replacement app can stream frames, upload designs to device slots and read
battery without any vendor service. Nordic UART is not identity, though:
manually select the exact glasses or HAT before any write, then use
`battery_query` and validate its reply before upload or power
commands. A Ninebot Z or any other bare-NUS peripheral must not activate this
spec.

## Hardware

| Property | Value |
|----------|-------|
| Models | CHEMION Original (glasses, model CHM-2000, FCC ID 2AGDD-FNT-CHM-2000), CHEMION HAT (cap; maker not established) |
| Chipset | Nordic nRF51 series (glasses; per public teardown) |
| Radio | BLE (Nordic UART Service on the glasses, Bluetooth 4.0) |
| Power | 2× AAA (glasses) |
| Glasses matrix | 9 rows × 24 cols, 2 bits per pixel, 54-byte frames. The manual counts 210 LEDs, so six of the 216 positions are empty; which six is unknown |
| HAT matrix | 12 × 32, 4 bits per pixel color, 1536-byte frames |
| Save slots | 5, numbered 1–5 (glasses, per the manual and the app). HAT unknown; 144 is a guess from an unexplained app constant |

### Button (glasses)

- Hold for more than 2 seconds: on or off.
- Short press: play the saved animation; press again for the next one.
- Press again while the power-on indicator shows: night mode, a dimmer display.

The serial number shows while the glasses are in standby.

## Initial Setup

No provisioning. Power the device on; it advertises immediately and accepts a
connection from any central — no account, PIN or bonding step exists in the app flow.

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | prefix `CHEMION` (glasses), `HAT` (cap); the owner can change it |
| Passphrase protection | not_applicable |
| Confidence | medium (from the app's connect flow; not yet replayed on hardware) |

After connecting, enable notifications on the notify characteristic. The app sends no
keep-alive. An earlier version of this page said to send message 5 every 5 seconds;
that message stops realtime streaming.

**Factory reset**: none documented and none found in the app — there is no credential
state to clear. Power-cycling drops the current connection, which is the remedy for
the usual failure mode: the device is still connected to another phone (one BLE link
at a time).

**Rebinding to a new controller**: just connect from the new one — nothing binds the
device to an owner. If the old phone keeps grabbing the link, remove the device from
its OS Bluetooth list so a cached bond stops auto-reconnecting.

## Protocol Summary

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | Nordic UART (glasses) | Primary service, CHEMION Original |
| `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | Command Write | Frames written here; long frames in 18-byte pieces |
| `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | Notify | Replies/notifications (layout from the app, not seen on hardware) |
| `4b0d67ea-2faf-4b3c-8c53-f6af0f0171f5` | HAT service | Primary service, CHEMION HAT |
| `4b0d67eb-2faf-4b3c-8c53-f6af0f0171f5` | Command Write | HAT frames (roles by convention, verify) |
| `4b0d67ec-2faf-4b3c-8c53-f6af0f0171f5` | Notify | HAT replies (roles by convention, verify) |

### Frame format

Every command is one frame:

```
[0xFA] [cmd] [lenHi] [lenLo] [payload …] [checksum] [0x55] [0xA9]
```

- `cmd` is the command **type**: `0x01` request, `0x02` reply, `0x03` stream,
  `0x04` notify, `0x05` error, `0x06` identify.
- `lenHi/lenLo` = payload length, big-endian.
- `checksum` = **XOR of the payload bytes only** (header, cmd and length excluded).
- Payloads embed a 2-byte big-endian message ID plus, almost always, a constant `0x01`.

Worked example — power off: `FA 01 00 03 00 02 01 03 55 A9`
(payload `00 02 01`, checksum `00^02^01 = 03`).

Short frames go out as one write with response. The app cuts messages 6, 10 and 13 into
consecutive 18-byte writes: build the whole frame, then split it. Messages 6 and 13 use
write without response, message 10 write with response.

### Commands

| Message ID | Type | Payload | Description |
|-----------|------|---------|-------------|
| 2 | request | `00 02 01` | Power off |
| 3 | request | `01 00 03` | Battery level query (reply on notify char) |
| 4 | request | `01 00 04 01` | Ready frame, sent before a slot upload |
| 5 | request | `01 00 05` | Stop realtime streaming (not a heartbeat) |
| 6 | stream | `01 00 06 <54 bytes>` | Realtime frame streaming (glasses path) |
| 7 | request | `01 00 07` | Read the device name |
| 9 | notify | `01 00 09` | Sound-reactive streaming marker |
| 10 | request | `01 00 0A <26 bytes>` | Write the device name (UTF-8, zero-padded) |
| 11 | request | `01 00 0B <slot> <countHi> <countLo>` | Slot upload start, with the number of frames (glasses; HAT sends empty payload) |
| 12 | request | `01 00 0C` | Slot upload end (glasses) |
| 13 | request | `01 00 0D 01 <55 bytes>` | One stored frame of an upload (glasses) |
| 14 | request | `01 00 0E <slot>` | Unknown; the app never sends it (glasses) |
| 16 | request | `01 00 10 <slot>` | Play a slot |
| 20 | request | `01 00 14 <slot>` | **Delete** a slot (both types) |
| 21 | request | `01 00 15` | Unknown; the app never sends it (glasses) |

Three further IDs are
loaded from values the static analysis could not resolve (likely 1, 8 and 15 or 17 —
status, old heartbeat, delete/DFU family per the 2015 wiki).

**Saving an animation (glasses):** ready frame (4), delete the slot (20), start (11), one
message 13 per frame, end (12), play (16). A stored frame is 55 bytes: one leading byte
(the app writes 30; meaning not established), then the 54 pixel bytes. A realtime frame
is the 54 pixel bytes alone. Four pixels share a byte, first pixel in the top two bits.

**Replies**, counting from the `0xFA` byte: success has byte 1 = `0x02` and byte 6 = the
message ID; an error has byte 1 = `0x05` and byte 5 = the message ID. The battery reply
is 11 bytes, and byte 7 is a level 0–5 meaning 0, 10, 25, 50, 75 or 100 %. The name
reply carries the name from byte 7.

**Private mode** is part of the name: the bytes `E2 81 A3 E2 81 A3` (an invisible
character, twice) in front of it.

Full byte-level frames, parameters and confidence notes are in the machine-readable
spec: `device-specs/devices/chemion-glasses.yaml`.

### Discovery

| Signal | Meaning |
|--------|---------|
| Name prefix `CHEMION` | CHEMION Original glasses — NUS service |
| Name prefix `HAT` | CHEMION HAT |
| Service `6e400001-…` | Glasses protocol endpoint |
| Service `4b0d67ea-…` | HAT protocol endpoint |

A renamed unit, or one in private mode, does not match the name prefixes. The app itself
scans by service UUID. `CoolLED` is not a known advertised name: the app only uses it to
label a scan result as a HAT.

### Cloud (not needed for control)

`api.chemi-on.com` and `content.chemi-on.com` serve the content store (fonts and
sound packs as ZIP) and login/SNS features. No command travels through them.

## Open Questions

- Whether the replies look on hardware the way the app reads them; verify with one HCI
  capture.
- What the leading byte of a stored frame means.
- What messages 14 and 21 do.
- Which six matrix positions of the glasses have no LED.
- HAT slot count, upload path, and 4 bpp nibble order/palette.
- HAT realtime-streaming route (its msgId-6 path emits an empty payload in the app).
- OTA: app v3.0.5 has no DFU path; the 2015 app had nRF legacy DFU, so old bootloaders
  may accept firmware — unexplored and not needed for control.

## Tools Used

- [x] APK static analysis (Dart AOT disassembly of the Flutter app)
- [x] Public prior reverse engineering (ChemionHacking wiki)
- [ ] HCI snoop of connect / battery / upload (pending — highest priority)

## References

- [gsuberland/ChemionHacking — 2015-era protocol reverse engineering](https://github.com/gsuberland/ChemionHacking)
- [CHEMION app on Google Play](https://play.google.com/store/apps/details?id=com.neofect.chemion)
- [CHEMION official site](https://www.chemionglasses.com/)

## Contributors

- @gsuberland — original 2015 CHEMION protocol reverse engineering
