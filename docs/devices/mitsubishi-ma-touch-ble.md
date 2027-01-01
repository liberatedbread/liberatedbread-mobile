# Mitsubishi MA Touch Thermostat (PAR-CT01MAU)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Mitsubishi Electric
> **Manufacturer Status**: Active

## Overview

A wired wall controller for Mitsubishi air conditioners with Bluetooth. A client can read the room temperature and set mode, temperature, fan and vanes.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

1. On the controller open Settings, Bluetooth and read the PIN.
2. Connect, turn on notifications and sign in: types 0001, 0003 and 0401, each with the PIN. Expect: Result 00 on each.
3. Read the status every 10 seconds. The controller drops a quiet link after about 16 seconds.
4. Before leaving send types 0403, 0101 and 0103.

## Pairing

No Bluetooth pairing. The PIN goes in the sign-in messages. Only one client can connect at a time.

## Protocol Summary

Frame: length (2), message number (0-7), body, 16-bit sum. All numbers low byte first. Long frames go out in 20-byte pieces. Temperatures are binary-coded decimal: `45 02` is 24.5 °C.

A client signs in with the PIN first. The YAML has the body layout for any temperature, fan or vane value.

| Service | Characteristic | Use |
|---|---|---|
| `0277df18-e796-11e6-bf01-fe55135034f3` | `e48c1528-e795-11e6-bf01-fe55135034f3` | Requests |
| `0277df18-e796-11e6-bf01-fe55135034f3` | `ea1ea690-e795-11e6-bf01-fe55135034f3` | Replies |
| `0277df18-e796-11e6-bf01-fe55135034f3` | `799e3b22-e797-11e6-bf01-fe55135034f3` | Firmware version |
| `0277df18-e796-11e6-bf01-fe55135034f3` | `def9382a-e795-11e6-bf01-fe55135034f3` | Software version |

| Command | Sent | What it does |
|---|---|---|
| `get_status` | `06 00 00 05 02 00 0d 00` | Ask for the status. |
| `turn_off` | `17 00 00 05 01 01 01 00 00 10 45 02 10 02 90 01 40 02 90 01 64 00 00 50 02` | Turn the unit off. |
| `turn_on` | `17 00 00 05 01 01 01 00 00 11 45 02 10 02 90 01 40 02 90 01 64 00 00 51 02` | Turn the unit on. |
| `mode_auto` | `17 00 00 05 01 01 02 00 00 79 45 02 10 02 90 01 40 02 90 01 64 00 00 ba 02` | Auto mode. |
| `mode_cool` | `17 00 00 05 01 01 02 00 00 09 45 02 10 02 90 01 40 02 90 01 64 00 00 4a 02` | Cool mode. |
| `mode_heat` | `17 00 00 05 01 01 02 00 00 11 45 02 10 02 90 01 40 02 90 01 64 00 00 52 02` | Heat mode. |
| `mode_dry` | `17 00 00 05 01 01 02 00 00 31 45 02 10 02 90 01 40 02 90 01 64 00 00 72 02` | Dry mode. |
| `mode_fan` | `17 00 00 05 01 01 02 00 00 03 45 02 10 02 90 01 40 02 90 01 64 00 00 44 02` | Fan mode. **Guess.** |
| `fan_auto` | `17 00 00 05 01 01 00 00 01 11 45 02 10 02 90 01 40 02 90 01 64 00 00 51 02` | Automatic fan speed. |
| `fan_high` | `17 00 00 05 01 01 00 00 01 11 45 02 10 02 90 01 40 02 90 01 63 00 00 50 02` | High fan speed. |
| `fan_medium` | `17 00 00 05 01 01 00 00 01 11 45 02 10 02 90 01 40 02 90 01 62 00 00 4f 02` | Medium fan speed. |
| `fan_low` | `17 00 00 05 01 01 00 00 01 11 45 02 10 02 90 01 40 02 90 01 60 00 00 4d 02` | Lowest fan speed on a three-speed unit. |
| `vane_auto` | `17 00 00 05 01 01 00 00 02 11 45 02 10 02 90 01 40 02 90 01 64 00 00 52 02` | Automatic vane. |
| `vane_swing` | `17 00 00 05 01 01 00 00 02 11 45 02 10 02 90 01 40 02 90 01 74 00 00 62 02` | Swinging vane. |

## How sure are we?

Good. The client this comes from runs on real controllers, and its recorded status frame matches the sum rule. Fan-only mode is disputed inside that project.

Not known yet:

- Fan-only mode byte (01 or 03).
- What the unknown status bytes mean.
- Whether message number 0 may be repeated.

See `device-specs/devices/mitsubishi-ma-touch-ble.yaml` for the full spec.
