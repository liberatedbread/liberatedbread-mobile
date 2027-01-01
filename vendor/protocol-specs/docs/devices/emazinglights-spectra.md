# EmazingLights Spectra

> **Status**: Research
> **Protocol**: BLE
> **Manufacturer**: EmazingLights
> **Manufacturer Status**: Abandoned (app delisted; firmware backend dead)

## Overview

EmazingLights Spectra is a programmable LED glove set for gloving light shows. The
system has two halves: the **gloves** themselves, and a **Smart Hub** (called
"PhotoHub" in its firmware-update metadata) that bridges them to your phone. The
phone never talks to the gloves directly — it sends commands over BLE to the hub,
which relays them to the gloves over a proprietary 2.4 GHz radio link.

The product is orphaned: the Android app (`com.emazinglights`) has been delisted
from Google Play, and the server that hosted firmware updates
(`www.facemeltcrew.com`) no longer exists (verified 2026-08-25 — the domain does
not resolve). The good news: **everything about controlling the gloves is local**.
The hub speaks an unencrypted, unauthenticated BLE protocol, fully mapped from the
delisted app, so a replacement app can drive the hardware without any vendor
infrastructure. The app's cloud API only provided community features (sharing
glove sets) and is not needed for control.

## Hardware

| Property | Value |
|----------|-------|
| Model | Spectra Smart Hub ("PhotoHub") + Spectra gloves |
| Chipset | Possible Qualcomm CSR101x family (medium-confidence UUID attribution, not proven) |
| Radio | BLE (phone↔hub); proprietary 2.4 GHz (hub↔gloves) |
| Power | Battery-powered hub (vendor recovery advice: power off or remove batteries) |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` with **manual device selection** |
| Setup AP / advertised name | Raw manufacturer layout unresolved; name is user-renamable and display-only |
| Passphrase protection | not_applicable |
| Confidence | medium (static analysis of the delisted app; no live capture yet) |

**Do not auto-match the old `0x454C` company ID or scan for raw ASCII
`LEHUB1`.** The app formats the little-endian company integer and payload as
hex before comparing with `4c4548554231`; that does not make the raw bytes a
contiguous ASCII marker. The direct-reading candidate is company `0x4c45` plus
payload `HUB1`. Company `0x004c` plus `EHUB1` can also satisfy an unpadded
formatted-hex comparison, so the raw layout remains unresolved. Neither raw
form contains contiguous `LEHUB1`.

Have the user select and confirm the hub manually. The trailing payload byte
`0x01` is the candidate pairing-active flag, pending a real AD capture. There
is no PIN, bonding or account. Connect and write commands directly; send the
exit-pairing-mode command (opcode `0x09`) when finished, mirroring the app.

**Factory reset**: there is no documented reset procedure and no credential state
to clear — the hub holds no network configuration and no pairing bonds. The
vendor's own recovery instruction for a misbehaving hub is to turn it off or
remove its batteries, then power it back on; it advertises again with the
pairing flag set. Whether stored modes and a custom hub name survive a battery
pull is unverified (low confidence).

**Rebinding to a new phone**: nothing binds the hub to a phone, so just connect
from the new one. If the old phone keeps auto-reconnecting and holding the link,
remove the hub from that phone's Bluetooth device list first.

## Protocol Summary

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `f4db6da0-2fcf-d296-a741-42ff6328ef42` | Command service | All commands |
| `58511d0a-2cd1-6188-5445-9f98c91be785` | Command characteristic | 20-byte framed commands (write) |
| `0788ead1-3899-45ac-0346-094599b058b8` | Housekeeping service | Battery / firmware version / rename |
| `e3daf87b-abe9-4a8f-9a42-1f27d2faa8fd` | Battery | Read (encoding unverified) |
| `b66dac3c-da9d-dabe-524b-32c864bbba0e` | Firmware version | Read; hex int, high byte = major, low = minor |
| `cba9b4f5-bfed-959d-5741-bf7340d19491` | Hub name | Read/write; rename writes name chars as ASCII hex |
| `8a97f7c0-8506-11e3-baa7-0800200c9a66` | OTA service | Qualcomm CSR firmware-update family |
| `210f99f0-8508-11e3-baa7-0800200c9a66` | OTA new image | 12-byte image header; the app also writes the block frames here |
| `2691aa80-8508-11e3-baa7-0800200c9a66` | OTA image content | Presumed image body; never written by the app (unverified) |
| `2bdc5760-8508-11e3-baa7-0800200c9a66` | OTA expected sequence | Notify; byte 0 = next block number |

### Command frame format

Every command is a fixed 20-byte frame written to the command characteristic:

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 1 | Header `0x55` |
| 1 | 1 | Opcode |
| 2 | 1 | Index / parameter |
| 3–18 | 16 | Payload, zero-padded |
| 19 | 1 | Checksum: XOR of bytes 0–18 |

Writes are plain GATT writes (no encryption, no authentication). In a live
preview, pace frames at **one per 200 ms** — that is the timing the original app
uses. In a stored glove-set sync, the app instead sends each frame as soon as the
previous write is acknowledged.

### Commands (opcodes)

| Opcode | Name | Payload | Description |
|--------|------|---------|-------------|
| `0x01` | writeModeSettings | index = mode slot, `[numColors, patternCode, 0, motionType, sequence, threshold, low, medium, high]` | Mode header; for a custom pattern the pattern code is the ID in its `0x07` frame |
| `0x02` | writeBlockSettings | index = mode slot, `[blockIndex, R, G, B, 0, sequence]` | One color of the sequence (1–8); one frame per color, in order |
| `0x03` | changeDisplayMode | `[mode]` | App sends `[1]` after a preview ("show uploaded mode") |
| `0x04` | changeRunMode | index `1`, `[0, 0]` (preview) or `[mode count, option]` (stored sync); index `3`, `[0, 0]` | `1` = run modes; `3` = direct color, sent once before `0x05` |
| `0x05` | setPWMColor | `[R, G, B]` | Set a direct color immediately |
| `0x07` | flashingPatternSettings | index = pattern ID, 14 bytes | Custom strobe/gap/fader pattern definition; ID `0xFF` in a preview, counting up from 34 in a stored sync |
| `0x09` | exitPairingMode | all zero | Leave pairing mode |
| `0x0A` | syncStarted | index `1` = start, `2` = end | Start and end bracket a stored sync; OTA sends start only |

The `0x07` payload, in order: strobe, gap, group gap, brightness speed, fader
speed, color repeat, group repeat, grouping number, first-color strobe,
first-color repeat, first-color position, ramp target, first-color gap,
gap up/down.

Motion type is 0 none, 1 speed, 2 tilt, 3 flux. `threshold` is a preset selector
(0 low, 1 medium, 2 high, 3 custom), not a boundary. Speed and flux use `low` and
`high` with `medium` 0; tilt puts its high value in `medium` and leaves `high` 0.

**Live preview** (mode slot 0, sequence 1): `0x01` → one `0x02` per colour →
optional `0x07` → `0x03(1)` → `0x04(1)`. Previewing a single colour is just one
`0x02` and then `0x03(1)`.

**Stored glove-set sync**: `0x0A(1)` → for each enabled mode (at most 6, numbered
from 1) and each of its two sequences: optional `0x07` → `0x01` → one `0x02` per
colour → then, once, `0x04(1)` with `[mode count, option]` → `0x0A(2)`. No `0x03`
is sent.

Both sequences come from static analysis and have not been run on hardware.
Opcode `0x06` is skipped in the app and presumed reserved.

### Firmware updates (OTA)

The app's updater flow is: CRC32 the image (zero-padded to a 16-byte multiple; an
aligned image still gains 16 zero bytes), send `syncStarted(1)`, write a 12-byte
header `[CRC32 LE][padded length LE][00 10 01 08]` to `210f99f0`, enable
notifications on `2bdc5760`, then send one block frame per notification and abort
on a 10-second stall. It never sends `syncStarted(2)`. Each block frame is 20
bytes: an XOR of the data and block-number bytes, 16 data bytes, `00`, and the
block number (2 bytes, little-endian).

A working transfer is unproven. The app writes the blocks to `210f99f0` rather
than to the image-content characteristic, and its sender fills in only the first
block, sending zeros for the rest. In practice this is moot today: the
vendor's firmware host is dead, so no image is available to flash unless one is
recovered from the community.

## Open Questions

- Raw manufacturer AD structure: company `0x4c45` + `HUB1` versus the
  unresolved `0x004c` + `EHUB1` alternative. Automatic discovery stays disabled
  until a capture chooses a real layout.
- The built-in flashing-pattern code table (lives in the app's bundled database;
  not yet extracted).
- Battery characteristic encoding (percent vs voltage).
- Whether the hub requires the `0x09` exit-pairing handshake before accepting
  mode writes, and whether the command characteristic notifies.
- `changeDisplayMode` / `changeRunMode` operand semantics beyond the values the
  app always sends.
- CSR chip attribution and OTA image/signature behavior; no local firmware was
  available to establish either.

## Tools Used

- [x] APK static analysis (jadx) of `com.emazinglights` v1.8
- [ ] HCI snoop / live capture against hardware (pending — see Open Questions)

## References

- [ACM TOSN 2023 BLE OTA survey — documents the Qualcomm CSR OTA service family](https://dl.acm.org/doi/fullHtml/10.1145/3579856.3595806)
- [EmazingLights (vendor site)](https://www.emazinglights.com/)
- OTA manifest `http://www.facemeltcrew.com/ios/testmanifest.json` — **dead**
  (domain unresolvable, verified 2026-08-25); recorded as orphan evidence

## Contributors

- Initial research: static analysis of `com.emazinglights` v1.8
