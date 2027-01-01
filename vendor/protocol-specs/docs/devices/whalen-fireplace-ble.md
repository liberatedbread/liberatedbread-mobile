# Whalen Bluetooth electric fireplace

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Whalen Furniture
> **Manufacturer Status**: Active

## Overview

An electric fireplace insert with a heater. A phone can set flames, logs, thermostat and timer.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Hold the flame button for 5 seconds until the display shows bt. Then connect to BLE003U.

## Pairing

No bonding. Anyone in range can connect while Bluetooth is on.

## Protocol Summary

Everything goes through `ffe1` in service `ffe0`. A write has 12 bytes, an answer 13:

`aa | type | flags | levels | 00 | setpoint | timer hours | timer minutes | … | checksum`

Flags: `80` on, `10` °F, `08` thermostat, `04` flames off. The checksum is the sum of the bytes
between the first and the last. `aa 01 00 … 01` asks for the state.

## How sure are we?

- **Good:** The state layout and the checksum. The app writes and reads it, and the temperature range matches the manual.
- **Maybe:** The thermostat bit probably is what lets the heater run.
- **Well supported:** the Bayside app uses the same bytes.
- **Not known:** Byte 11 of the answer.
- **Not known:** The fault numbers.

See `device-specs/devices/whalen-fireplace-ble.yaml` for the full spec.
