# Nautilus and Schwinn Bluetooth Consoles

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Nautilus, Inc. (now BowFlex / Johnson Health Tech)
> **Manufacturer Status**: Unsupported

## Overview

Older Nautilus and Schwinn bikes, ellipticals and treadmills with their own Bluetooth
format: Schwinn 170 and 270, Nautilus B616 and B628, and the Nautilus E, M and T
series. The console streams speed, cadence, power, heart rate and resistance,
depending on the machine. No way to control a machine is known.

Newer machines such as the Schwinn IC4 use the standard fitness service instead. The
Max Trainer is not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised names | Start with `SCHWINN 170/270`, `SCHWINN T`, `SCHWINN 570T`, or `NAUTILUS` and B, E, M, T or 616 |
| Confidence | medium (one open-source client, not tried) |

Wake the console, connect, subscribe to both data characteristics and send the start
message once. If a console will not sync, the Schwinn 170 manual says to unplug it for
5 minutes.

## Pairing

None known.

## Protocol Summary

| Characteristic | Use |
|---|---|
| `1717b3c0-9803-11e3-90e1-0002a5d5c51b` | Write `07 01 d3 00 1f 05 01` once |
| `a46a4a80-9803-11e3-8f3c-0002a5d5c51b` | Data |
| `6be8f580-9803-11e3-ab03-0002a5d5c51b` | Data |

The service differs from machine to machine, which tells you the kind; the spec lists
all 13. Messages have no type byte, so go by length. Two-byte values are
little-endian.

| Machine | Length | Fields |
|---|---|---|
| Nautilus bikes | 14 | Cadence at 1, speed × 100 at 3, power × 100 at 6 |
| Schwinn 170/270 | 14 | Speed × 100 at 3, power × 100 at 6 |
| Schwinn 170/270 | 17 | Running count of pedal turns at 4 |
| Ellipticals | 14 or 12 | Two layouts; see the spec |
| Bikes and ellipticals | 20 | Heart rate at 16, resistance at 18 |
| Treadmills | 12 | Speed × 100 at 3, incline at 6 |

Speed is in miles per hour on most of them. The B616 sends km/h unless its console is
set to miles.

## Firmware update

The vendor's Bowflex Toolbox app updates some consoles over Bluetooth, on service
`05da75e0-2f49-11e6-93a8-0002a5d5c51b`. The console asks the user to confirm on its own
screen first. The firmware comes inside the app, in three packages for one machine class
(43). Which models that covers isn't known, so check with the read-only `console_info`
command before anything else. Nobody here has tried an update.

See `device-specs/devices/nautilus-schwinn-consoles.yaml` for the full spec.

## References

- [qdomyos-zwift](https://github.com/cagnulein/qdomyos-zwift) (GPL-3.0)
- [Schwinn 170 owner's manual (PDF)](https://download.bowflex.com/supportdocs/AM_OM/Schwinn/SCH.170.MY16.AM.OM.WARR.EN.pdf)
