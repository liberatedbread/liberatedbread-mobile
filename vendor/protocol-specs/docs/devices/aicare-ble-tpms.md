# AiCare iTPMS tyre pressure sensors

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: AiCare (Shenzhen ElinkThings)
> **Manufacturer Status**: Active

## Overview

Battery sensors for tyre valves that broadcast pressure, temperature and battery voltage. They are
sold under many names for the iTPMS app.

A silent sensor looks the same as one out of range. Show how old each reading is.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised services | `0000fbb0-0000-1000-8000-00805f9b34fb` or `0000fbc0-0000-1000-8000-00805f9b34fb` |
| Advertised name | Starts with `T` or `t` (the app skips others) |
| Manufacturer data | Starts `ac 00` when not scrambled |
| Confidence | medium (not tried by this project) |

Nothing to set up. Scan and decode.

## Pairing

None. The sensor never accepts a connection.

## Protocol Summary

Put the two company bytes in front of the manufacturer data first.

| Byte | Meaning |
|---|---|
| 0, 1 | `ac 00` |
| 2 | Voltage: × 0.01 + 1.22 |
| 3 | Pressure: × 3.144 kPa |
| 4 | Temperature: minus 55 °C |
| 5 | State: 1 leaking, 2 inflating |
| 7 | Check byte |

The check byte picks the pressure rule. A plain sum means the rule above. An XOR means × 3.38 +
69.7 − 100. If neither fits, the first 8 bytes are scrambled with TEA and a fixed key, which the
spec lists.

See `device-specs/devices/aicare-ble-tpms.yaml` for the full spec.

## How sure are we?

The plain frame is confirmed by the vendor's app and an independent decoder. The scrambled frame
comes only from machine code in the app. The two sources read byte 8 differently.

## References

- [tpms_ble, a Home Assistant decoder](https://github.com/bkbilly/tpms_ble)
