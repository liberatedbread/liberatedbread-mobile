# Parrot Flower Power

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Parrot
> **Manufacturer Status**: Unsupported

## Overview

A plant sensor on a stake. It measures light, soil moisture, soil fertility, and air and soil
temperature. Parrot published the protocol. The cloud is not needed.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

1. Put in an AAA alkaline battery.
2. Connect and read straight away. The sensor hangs up about a second after the last request.

## Pairing

Not needed.

## Protocol Summary

All UUIDs are `39e1XXXX-84a8-11e2-afba-0002a5d5c51b`. The low byte comes first.

| Where | What |
|---|---|
| `fa01` to `fa05` | Raw light, conductivity, soil and air temperature, moisture |
| `fa06` | Seconds between live readings, 0 is off |
| `fa07` | The sensor's own light |
| `fa09`, `fa0a`, `fa0b` | Moisture in %, air temperature in °C, daily light (firmware 1.1.0 and later) |
| `fb00`, `fc00` | Stored history |

The spec has the formulas that turn the raw numbers into units.

## How sure are we?

- **Good:** the readings. Parrot's document and several open-source clients agree.
- **Disputed:** the formula for conductivity. Parrot's own client does not convert it.
- **Good:** the history transfer has the low byte first. Parrot's document says the
  opposite, but the vendor app and WatchFlower agree.
- **Not known:** what is inside a history entry, and the units of three extra values.

See `device-specs/devices/parrot-flower-power.yaml` for the full spec.
