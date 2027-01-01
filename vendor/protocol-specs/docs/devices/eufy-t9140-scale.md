# eufy Smart Scale T9140

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: eufy (Anker Innovations)
> **Manufacturer Status**: Active

## Overview

An early eufy Bluetooth scale. It sends weight and a body impedance number, and it keeps readings taken with no phone near. The T9146 to T9150 scales use other protocols.

!!! warning "Weight and impedance from this spec are for information only"
    The layout was read from an app and not checked on a scale. People with a pacemaker or other implant should not use the impedance measurement.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Advertised name | `eufy T9140` |
| Service | `ffb0`, a generic number |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

1. Step on the scale to wake it.
2. Connect at once and subscribe to the notify characteristic. Expect: notifications while it measures.

**Factory reset**: No reset steps were found.

## Pairing

None was seen in the app.

## Protocol Summary

Commands go to `ffb1`: `ac 02`, four bytes, a kind byte, and the sum of those five. Readings come from `ffb2`.

| Byte 6 | Meaning |
|---|---|
| `ce` | Weight, still moving |
| `ca` | Settled weight: bytes 2-3, high byte first, tenths of a kg |
| `cb` | Impedance, raw |
| `cc` | Settings and power events |
| `cf` | Start and end of stored readings |

See `device-specs/devices/eufy-t9140-scale.yaml` for every field.

## How sure are we?

Medium. It was read from an old version of the vendor's app. The weight unit is clear from the app's own conversion. The impedance unit is not known.

Still unknown:

- Impedance unit and the body fat formula.
- Protocols of the T9120, T9130 and the T9146 to T9150 scales.

## References

- [Home Assistant EufyLife integration](https://www.home-assistant.io/integrations/eufylife_ble/)
- [eufy-smart-scale-ble](https://github.com/Skriipt/eufy-smart-scale-ble)
