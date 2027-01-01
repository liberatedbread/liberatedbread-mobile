# MySmartBlinds Blind Motors

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: MySmartBlinds
> **Manufacturer Status**: Active

## Overview

Motors that fit inside horizontal blinds and tilt the slats. A client needs the key that the owner's app gave the blind.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

1. Connect and write the key to 1409.
2. Write a position to 1403.

## Pairing

The blind wants its key after connecting. No Bluetooth bond.

## Protocol Summary

Write the key (6 bytes, then `01`) to `1409`, then one byte to `1403`: 0 down, 100 open, 200 up.

| Service | Characteristic | Use |
|---|---|---|
| `00001400-1212-efde-1600-785feabcd123` | `00001401-1212-efde-1600-785feabcd123` | Name |
| `00001400-1212-efde-1600-785feabcd123` | `00001402-1212-efde-1600-785feabcd123` | Status |
| `00001400-1212-efde-1600-785feabcd123` | `00001403-1212-efde-1600-785feabcd123` | Slat position |
| `00001400-1212-efde-1600-785feabcd123` | `00001404-1212-efde-1600-785feabcd123` | Version |
| `00001400-1212-efde-1600-785feabcd123` | `00001405-1212-efde-1600-785feabcd123` | Clock |
| `00001400-1212-efde-1600-785feabcd123` | `00001407-1212-efde-1600-785feabcd123` | Calibration and firmware |
| `00001400-1212-efde-1600-785feabcd123` | `00001409-1212-efde-1600-785feabcd123` | Key |
| `00001400-1212-efde-1600-785feabcd123` | `0000140a-1212-efde-1600-785feabcd123` | Calibrated |
| `00001400-1212-efde-1600-785feabcd123` | `00001501-1212-efde-1600-785feabcd123` | Schedule |
| `00001400-1212-efde-1600-785feabcd123` | `00001502-1212-efde-1600-785feabcd123` | Summer time |
| `00001400-1212-efde-1600-785feabcd123` | `00001503-1212-efde-1600-785feabcd123` | Answers |
| `00001400-1212-efde-1600-785feabcd123` | `00001603-1212-efde-1600-785feabcd123` | Room settings |
| `00001400-1212-efde-1600-785feabcd123` | `00001651-1212-efde-1600-785feabcd123` | Sensors |

| Command | Sent | What it does |
|---|---|---|
| `set_position` | `<position>` | Tilt the slats. |
| `close_down` | `00` | Close, slats down. |
| `open` | `64` | Open, slats flat. |
| `close_up` | `c8` | Close, slats up. |
| `step_up` | `f1` | One step up. |
| `step_down` | `f0` | One step down. |
| `send_key` | `<key>` | Send the key. |

## How sure are we?

Fairly sure of the position and key. The sensor values and status bits are from the app alone.

Not known yet:

- Units of the six sensor values.

See `device-specs/devices/mysmartblinds.yaml` for the full spec.
