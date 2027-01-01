# WHOOP strap (4.0, 5.0 and MG)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: WHOOP
> **Manufacturer Status**: Active

## Overview

A screenless band. Live heart rate is available without the vendor's membership. A bonded client can also fetch the recorded data.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Free the strap from the vendor app first. It holds one bond.

## Pairing

Tap the strap firmly and repeatedly until its light flashes blue. On a 5.0 or MG, sliding on the charger works too. Write the battery question with response; that starts the bond.

## Protocol Summary

WHOOP 4.0 uses service `61080001-8d6d-82b8-614a-1c8cb0f8dcc6`, the 5.0 and MG use
`fd4b0001-cce1-4033-93ce-002d5875f58a`. Commands go to `…0002`, answers come on `…0003`, events on
`…0004`, data on `…0005`.

A 4.0 frame is `aa`, length (2 bytes, low byte first), CRC-8 of the length, type, counter,
command, data, CRC-32. The CRC-32 is the ordinary one, from the type byte onward.

`aa 08 00 a8 23 8c 03 01 7d 5e c6 27` starts live heart rate.

## How sure are we?

- **Good:** UUIDs and roles. The app and two projects agree.
- **Good:** The 4.0 frame. Both checksums fit every published capture we tried.
- **Good:** Bonding. It was worked out on real straps.
- **Maybe:** The beat interval is probably in milliseconds.
- **Maybe:** The battery pack probably uses 11500001-6215-11ee-8c99-0242ac120002.
- **Maybe:** The 5.0 frame header was read in the app and an open client, but no capture was checked here.
- **Not known:** Most fields of the history records.
- **Not known:** Destination and source numbers in the 5.0 frame.
- **Not known:** Which products use the three other service bases.

See `device-specs/devices/whoop-band.yaml` for the full spec.
