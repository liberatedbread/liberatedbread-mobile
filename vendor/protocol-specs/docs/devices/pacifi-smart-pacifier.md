# Pacif-i Smart Pacifier

> **Status**: Spec Available (untested)
> **Protocol**: BLE (broadcast only)
> **Manufacturer**: Blue Maestro Ltd
> **Manufacturer Status**: Unsupported

## Overview

A baby's pacifier with a temperature sensor. It broadcasts its temperature, so a phone
only has to listen. Both of Blue Maestro's apps for it are gone from the stores.

There are two versions with different broadcasts. The one whose data starts with `5a` also
reports its battery and highest reading, and has to be told to start measuring. Nothing
found says which came first.

**It is not a medical device.** Do not use it to judge a fever or decide on medicine.
It is years old and holds a coin cell, which is dangerous if swallowed. Before every
use, pull it in all directions and look for cracks, and throw it away at the first sign
of damage. Never boil or microwave it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's apps and booklet, not tried) |

Press the coloured front to switch it on; hold it for three seconds to switch it off.
On the `5a` version, connect once and send a start command. No reset was found.

## Pairing

None; the booklet says it never bonds with a phone. The `a0` version's buzzer needs a
code it broadcasts only in link mode, and how to start link mode was not found.

## Protocol Summary

Manufacturer data, company ID `0x0133` (`33 01` on air). Blue Maestro's other sensors use
the same ID, so check the next byte: it is `a0` or `5a`.

| Offset | Version `a0`, low byte first | Version `5a`, high byte first |
|---|---|---|
| 1 | 0 for a temperature; otherwise a link code follows | Battery |
| 2 | Temperature × 10 (2 bytes) | Mode: 0 idle, 1 timed, 2 continuous |
| 3 | | Temperature × 10 (2 bytes, signed) |
| 5 | | Highest this session × 10 (2 bytes) |
| 7 | | Highest last session × 10 (2 bytes) |
| 9 | | Measurement time, seconds (2 bytes) |
| 11 | | Sleep interval (2 bytes) |
| 13 | | Passcode (2 bytes) |

`a0 00 70 01` is 36.8 °C. Never show or log the link code or passcode.

The `5a` version takes one-letter commands on the Nordic UART service: `c` measures until
stopped, `t` takes a timed reading and `s` stops. It answers `o` for success and `e` for
an error.

See `device-specs/devices/pacifi-smart-pacifier.yaml` for the full spec.

## References

- [Instruction booklet](https://manualzz.com/doc/68930523/bluemaestro-pacif-i-instruction-booklet)
- [Blue Maestro](https://bluemaestro.com)
