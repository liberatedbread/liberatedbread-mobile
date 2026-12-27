# Keiser M Series (M3i, M3iX, M5i)

> **Status**: Spec Available (untested)
> **Protocol**: BLE (broadcast only)
> **Manufacturer**: Keiser Corporation
> **Manufacturer Status**: Active

## Overview

These indoor bikes and ellipticals put the ride in their Bluetooth advertisement:
cadence, power, heart rate, energy, time, distance and gear. A phone only has to
listen. There is no pairing, no connection and nothing to control. Keiser publishes
the format itself.

The M3i Studio is reported to use the standard Bluetooth fitness-machine service
instead, and is not covered here. The older M3 and M3+ have no Bluetooth.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` (listen only) |
| Advertised name | `M3`, on every model |
| Confidence | medium (Keiser's own sources, not tried) |

Turn the pedals to wake the computer. For the first turn it shows `bid` and the
bike's ID, which is also in the data, so you can tell bikes in a room apart. The
M3i manual (pages 13–14) explains how to change the ID and switch between miles
and kilometres. There is nothing to reset.

## Pairing

None. Anyone nearby can read the broadcast, heart rate included.

## Protocol Summary

Match company ID `0x0102` (`02 01` on air). The bytes after it, little-endian:

| Offset | Size | Field |
|---|---|---|
| 0–1 | 2 | Firmware: read the hex digits, so `06 24` is 6.24 |
| 2 | 1 | Data type: 0 live, 1–99 finished interval, 128–227 live interval, 255 finished ride |
| 3 | 1 | Bike ID |
| 4 | 2 | Cadence × 10 |
| 6 | 2 | Heart rate × 10; 0 means no strap |
| 8 | 2 | Power, W |
| 10 | 2 | Energy, kcal |
| 12–13 | 2 | Minutes, seconds |
| 14 | 2 | Distance × 10; top bit set means kilometres |
| 16 | 1 | Gear 1–24, from firmware 6.21 |

Watch out for:

- **Old firmware is slow.** Up to 6.20 a bike broadcasts only every 2 s; from 6.32
  it is about three times a second.
- **Clear the unit bit first.** Keiser's sample parser leaves it in the distance.
- **Not every packet is live.** Types 1–99 and 255 are averages and totals.

See `device-specs/devices/keiser-m-series.yaml` for the full spec.

## References

- [Keiser Developer Zone: M Series direct communication](https://dev.keiser.com/mseries/direct/)
- [Keiser.MSeries.BLE-Parser](https://github.com/KeiserCorp/Keiser.MSeries.BLE-Parser) (MIT)
- [M3i manual (PDF)](https://static.keiser.com/media/keiser-m3i-indoor-stationary-bike-manual.pdf)
