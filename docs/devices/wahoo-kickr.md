# Wahoo KICKR trainers and bikes

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Wahoo Fitness
> **Manufacturer Status**: Active

## Overview

Indoor trainers with standard power and fitness services, plus Wahoo commands for level, fixed power and simulation.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Plug it in and close other training apps, then connect.

## Pairing

None for Bluetooth control. Newer units ask for a bond before they accept Wi-Fi details.

## Protocol Summary

Write to `a026e005-…` in the cycling power service. Numbers have the low byte first.

| Bytes | Meaning |
|---|---|
| `42 64 00` | Hold 100 W |
| `41 05` | Level 5 |
| `40 ff 1f` | About half resistance. The value runs backwards: `ff 3f` is none, `00 00` is full |
| `46 48 81` | 1 percent uphill. 32768 is flat |
| `43 34 21 28 00 58 02` | Simulation: 85 kg, rolling 0.040, drag 0.6 |

The answer is `01`, the command, `01` for done or `40` for not supported, `00` and the value.

## How sure are we?

- **Good:** Level, fixed power and simulation on a KICKR BIKE, with the answers.
- **Good:** Gears, buttons and tilt of the KICKR BIKE.
- **Good:** The slope direction and the fixed resistance, from the vendor app.
- **Maybe:** KICKR trainers that are not bikes probably take the same commands.
- **Not known:** Whether KICKR trainers that are not bikes take the same commands. The vendor app sends no unlock command first.
- **Not known:** Any factory reset.
- **Not known:** The Bluetooth protocol of ELEMNT bike computers.

See `device-specs/devices/wahoo-kickr.yaml` for the full spec.
