# Bowers & Wilkins headphones

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Bowers & Wilkins
> **Manufacturer Status**: Active

## Overview

The Px7 S3 and Px8 S2 headphones, and probably others of the same family. They take short messages over Bluetooth LE for noise cancelling, sound and battery.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Pair the headphones with the phone.
2. Connect and subscribe to cb909093 and df55d475.
3. Write 04 0b 12 0c 08 to read the battery.

Pair with the phone first, and close the vendor app.

## Pairing

Pair with the phone first, as for music.

## Finding it

The vendor app scans for manufacturer data with company id `0x014F`. The maker's
other Bluetooth products use the same id.

## Protocol Summary

| Characteristic | Use |
|---|---|
| `ada50ce9-…` | Requests |
| `cb909093-…` | Replies |
| `df55d475-…` | Changes |

Read: `04 0b 12`, command, group. Write: length, `0b 92`, command, group, data length (2, low byte
first), data as MessagePack. A reply starts `0c 92` and has no length byte in front.

| Group:command | Use |
|---|---|
| `08:0c` | Battery percent |
| `03:01` / `03:02` | Read / set noise control |
| `04:2a` / `04:29` | Read / set the five sound bands, −60 to 60 |
| `04:2c` / `04:2b` | Read / set the fixed sound mode |
| `02:06` / `02:05` | Read / set automatic off, in minutes |
| `02:01` | Firmware |

## How sure are we?

- **Checked by px8ctl on a Px8 S2:** setting the sound bands.
- **From its documents:** the other settings, on a Px7 S3 only.
- **Not covered:** the Zeppelin, Panorama and Formation speakers, and older headphones.

See `device-specs/devices/bowers-wilkins-headphones.yaml` for the full spec.
