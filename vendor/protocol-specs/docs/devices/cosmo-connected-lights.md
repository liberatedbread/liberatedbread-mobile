# Cosmo Connected helmet and bike lights

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Cosmo Connected
> **Manufacturer Status**: Active

## Overview

Brake and turn lights for helmets and bikes, with an optional remote on the handlebar. An app on the phone changes their settings.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Turn the light on.
2. Connect and read the battery.

Nothing to set up.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

Find a light by the company number it advertises: 48217 Moto, 48224 Bike, 48225 remote, 48226 Ride,
56058 Vision.

| Light | Battery | Command |
|---|---|---|
| Moto | `2a19` | `b1651234-…` |
| Bike, Ride, Vision | `b2651000-…` | `b2650200-…` |

| Bytes, bike lights | Use |
|---|---|
| `15` / `16` | Position light on / off |
| `13` / `14` | Hazard light on / off |
| `56` and a number | Brightness, 0 to 100% |
| `53` and a number | Brake sensitivity, 0 to 200% |
| `40` and a number | Minutes until sleep |
| `12` / `11` / `10` | Left signal / right signal / off |
| `55` and `01` or `00` | Automatic brightness |
| `52` and `01` or `00` | Brake light on or off |
| `39` and a number | Look of the turn signal, 0 to 4 |

For Moto, `0f` and `10` switch the position light, and `06` and `04` the hazard light.

## How sure are we?

- **From the app:** UUIDs and commands.
- **Fuzzy:** whether a light advertises its service. The app finds lights by company number instead.
- **Not seen on the air** by us.

See `device-specs/devices/cosmo-connected-lights.yaml` for the full spec.
