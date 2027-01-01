# Unit 1 smart helmets and lights

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Unit 1
> **Manufacturer Status**: Active

## Overview

Helmets and lights with turn signals, a brake light and fall detection. One-byte commands select presets and show the lights.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Switch the helmet on and connect over Bluetooth.

## Pairing

The app was not seen asking for a code. The remote can be paired in the first minute after power-on.

## Protocol Summary

Service `00004523-1212-efde-1523-785feabcd120`. Write one byte to characteristic `4525`.
Examples: `13`, `19`, `1b` for presets 1 to 3, `05` and `08` to show the turn signals.
Read `4524` for the state. Longer messages go to `8533` as `02 | type | data | 03`.

## How sure are we?

- **Good:** Names, service, one-byte commands and states. The app spells them out.
- **Maybe:** Battery values are probably percent.
- **Maybe:** The nine bytes of the lights message are a guess.
- **Maybe:** Partner helmets may not know every command.
- **Not known:** Whether the battery values are percent.
- **Not known:** Whether the helmet needs a Bluetooth bond.
- **Not known:** The layout of the lights message.
- **Not known:** Which commands work on which model.

See `device-specs/devices/unit1-smart-helmets.yaml` for the full spec.
