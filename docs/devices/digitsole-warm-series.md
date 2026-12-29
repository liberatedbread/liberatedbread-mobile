# Digitsole Warm Series Insoles

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Digitsole (Zhortech)
> **Manufacturer Status**: Active

## Overview

A pair of heated insoles for the Warm Series V7 app. A client connects to the right insole, which
passes commands to the left one.

Cold feet may not feel a burn, so set the timer.

**This heats clothing worn against the body and can burn skin.** Start low, keep Off within one tap,
and do not use it on anyone who cannot feel or react to heat.

What the heater does when the connection is lost is not known, so send Off before disconnecting.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `ZTWarm` (not confirmed) |
| Confidence | medium (from the vendor's app, not tried) |

Charge both insoles first. The app finds them by a code printed for the pair, which holds their
two addresses. The name comes from the maker's library and has not been seen on a real pair.

## Pairing

None. Anyone nearby may be able to turn the heat on.

## Protocol Summary

Service `99ddcdab-a80c-4f94-be5d-c66b9fba40cf`. Write commands to `99dd0014…`. Numbers are low
byte first, and temperatures are tenths of a degree Celsius.

| Send | Meaning |
|---|---|
| `31 40 01 40 01` | Heat right and left to 32 °C. The app offers 20 to 45 |
| `30` | Stop |
| `32 08 07 01` | Stop after 1800 seconds |
| `32 00 00 00` | Cancel the timer; heating goes on |
| `33`, `34` | Ask for the targets, or the time left |

Answers come on `99dd0105…`: `02 05` right target, `02 06` left target, `02 07` time left.
Battery percent is on `99dd0016…`, right in byte 0 and left in byte 2.

See `device-specs/devices/digitsole-warm-series.yaml` for the full spec.

## References

- [Digitsole Warm Series V7](https://apps.apple.com/us/app/digitsole-warm-series-v7/id1574140201)
