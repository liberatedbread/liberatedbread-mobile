# Bosch Levelling Remote lasers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Bosch Power Tools
> **Manufacturer Status**: Active

## Overview

Line lasers and rotary lasers that the Bosch Levelling Remote app controls. This covers how to find them, the message frame, and the commands for line lasers.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Turn on Bluetooth on the laser.
2. Connect and find which serial module it has.
3. Subscribe, then send a request.

The laser works without an app.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

Request: mode `c0`, command, length, data, checksum. Reply: status, length, data, checksum.
The checksum is CRC-8 with polynomial `a6` and start value `aa`.

| Command | Use |
|---|---|
| `46` | Device information |
| `47` | State: warnings, lasers, battery, temperature |
| `48` | Motor |
| `49` | Lasers: bit 0 horizontal, 1 vertical, 2 plumb, 6 tilt alarm off, 7 buzzer |
| `4a` | Remote key |
| `4b` | Power profile: 1 maximum, 2 medium, 3 low |
| `4f` | State of a second-generation line laser |

These are for line lasers (GCL). Rotary lasers (GRL) use other commands that are only listed.

## How sure are we?

- **From the app:** UUIDs, frame, checksum and command numbers.
- **Also from the app:** the order of the bits in the laser and state bytes, and the serial characteristic of each module.
- **Raw on purpose:** battery voltage, battery level and time left. Their units were not found.

See `device-specs/devices/bosch-leveling-lasers.yaml` for the full spec.
