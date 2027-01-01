# BOSS Katana Gen 3 amplifier

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: BOSS (Roland)
> **Manufacturer Status**: Active

## Overview

A guitar amplifier. With the optional BT-DUAL adaptor it takes Roland system-exclusive messages over standard Bluetooth MIDI. The same messages work over USB MIDI.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Fit the BT-DUAL adaptor and turn the amplifier on.
2. Connect to KATANA 3 MIDI and subscribe.
3. Send the identity request.
4. Turn on editor mode so that changes are reported.

The BT-DUAL adaptor must be fitted. No account is needed.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

| Part | Bytes |
|---|---|
| Header | `f0 41 10 01 05 07` |
| Write / read | `12` / `11` |
| Address | 4 bytes |
| Data, or size to read | |
| Checksum | 128 minus (sum of address and data, mod 128), mod 128 |
| End | `f7` |

Add the offset to the last byte of the block address. Every address byte stays below 128.
The current sound starts at `20 00 00 00`.

| Block | Address | Offsets |
|---|---|---|
| Name | `20 00 00 00` | 16 letters |
| Amplifier | `20 00 06 00` | 0 gain, 1 volume, 2 bass, 3 middle, 4 treble, 5 presence, 7 type |
| Switches | `20 00 08 00` | 0 booster, 1 mod, 2 FX, 3 delay, 4 delay 2, 5 reverb |

Over Bluetooth, wrap each message as the MIDI standard says.

## How sure are we?

- **From the app:** the header, checksum, addresses and ranges.
- The addresses in the table are the ones the app sends. Its map is already written with 7 bits to a byte.
- **From the manual:** the advertised name.

See `device-specs/devices/boss-katana-gen3.yaml` for the full spec.
