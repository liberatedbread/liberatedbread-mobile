# Vitruvian V-Form and Trainer+

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Vitruvian
> **Manufacturer Status**: Active

## Overview

A strength trainer with two motor-driven cables. It reports cable position, speed, force and repetitions.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Nothing to set up for Bluetooth. Close the vendor's app first.

## Pairing

None needed.

## Protocol Summary

Read `90e991a6-c548-44ed-969b-eb541014eae3` again and again; it does not notify. Every number is
little endian.

| Bytes | Meaning |
|---|---|
| 0-3 | Running count |
| 4-5, 10-11 | Left and right position, 0.1 mm |
| 6-7, 12-13 | Left and right velocity |
| 8-9, 14-15 | Left and right force / 100 |
| 16-17 | Status bits. 0x8000 means the load was dropped |
| 18 | Danger level, raw, on longer messages |
| 19 | Intensity, raw, on longer messages |

Commands go to `6e400002-b5a3-f393-e0a9-e50e24dcca9e`: `05 00 00 00` stops, `0a 00 00 00` resets,
`03 00 00 00` starts the loaded set.

## How sure are we?

- **Good:** The sample layout and its byte order. Three programs agree.
- **Good:** Stop and reset. Both are used by an open app every day.
- **Maybe:** Force is in kilograms in one open app and in percent in the other.
- **Maybe:** The program frame comes from one open app. It decides the load, so check it before use.
- **Not known:** Whether force is in kilograms or percent.
- **Not known:** The unit of velocity.
- **Not known:** The scale of the averages after byte 20.
- **Not known:** How Wi-Fi is set up.

See `device-specs/devices/vitruvian-cable-trainers.yaml` for the full spec.
