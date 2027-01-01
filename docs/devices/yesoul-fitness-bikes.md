# YESOUL exercise bikes

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: YESOUL
> **Manufacturer Status**: Active

## Overview

Indoor bikes that send cadence, power and resistance over Bluetooth LE.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

None for live data.

## Pairing

None needed.

## Protocol Summary

Read `fff1`. The bike answers `f5 10 10 20 f6`. Write `f5 20 20 40 f6` to `fff1`, then
subscribe to `fff4`. Each message has 12 bytes:

`51 1c | raw value (2) | resistance | 00 | cadence | power (2) | checksum (2) | ff`

Two-byte values have the high byte first. The checksum is the sum of the raw value,
resistance, cadence and power.

The standard fitness machine service is there as well.

## How sure are we?

- **Good:** Cadence, power, resistance and the checksum on a G1M Plus. 299 captured frames fit.
- **Good:** The opening exchange. The vendor app and the capture agree.
- **Maybe:** Bytes 2 and 3 are called distance by an open app, but they went up and down in the capture.
- **Maybe:** Other YESOUL bikes probably send the same frame.
- **Not known:** What bytes 2 and 3 of the live frame mean.
- **Not known:** How to change resistance.
- **Not known:** Any factory reset.

See `device-specs/devices/yesoul-fitness-bikes.yaml` for the full spec.
