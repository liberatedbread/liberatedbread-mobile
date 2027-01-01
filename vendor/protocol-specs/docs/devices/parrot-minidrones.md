# Parrot Minidrones (Bluetooth LE)

> **Status**: Spec Available (untested)
> **Protocol**: BLE GATT
> **Manufacturer**: Parrot SA
> **Manufacturer Status**: Abandoned

## Overview

Parrot's small drones: **Rolling Spider, Airborne, Hydrofoil, Swing and Mambo**. Parrot's larger Wi-Fi drones are in [their own spec](parrot-arsdk-drone.md).

**Safety:** open propellers. Know how to land and how to cut the motors before you take off. Cutting the motors makes the drone fall.

The machine-readable spec is `device-specs/devices/parrot-minidrones.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Names | Start with `RS_`, `Mars_`, `Travis_`, `Maclan_`, `Mambo_`, `Blaze_`, `Swat_` or `NewZ_` |
| Scan data | Company `0043` |
| Services | `9a66xxxx-0800-9191-11e4-012d1540cb8e` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. Put the drone on a flat floor and switch it on. Wait for green lights.
2. Connect. No pairing is needed.
3. Turn on notifications on `fb0e`, `fb0f`, `fb1b`, `fb1c` and the `fd2x` and `fd5x` channels.
4. Wait 100 ms and send the date.

**Factory reset:** No button reset was found in the Rolling Spider guide.

**Rebinding:** Connect again.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | none |
| Confidence | medium |

Parrot's guide says the drone does not show in the phone's Bluetooth list; the app connects directly.

## Protocol Summary

```
type | counter | project | class | command (2, low byte first) | values
```

| Characteristic | Use |
|----------------|-----|
| `fa0a` | Steering, every 50 ms |
| `fa0b` | Commands |
| `fa0c` | Emergency stop |
| `fa1e` | Answer to `fb0e` messages |
| `fb0e` | Flying state and settings |
| `fb0f` | Battery |

| Command | Frame |
|---------|-------|
| Take off | `04 seq 02 00 01 00` |
| Land | `04 seq 02 00 03 00` |
| Flip | `04 seq 02 04 00 00` and direction (4 bytes) |
| Steer | `02 seq 02 00 02 00`, active, roll, pitch, yaw, climb, time (4) |

Battery example: `02 01 00 05 01 00 50` is 80 %.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Command numbers and value types, from Parrot's own command file.
- Services, frame, battery and flying state. Two open clients agree.

**Maybe**

- Emergency stop: one client uses `fa0c`, the other `fa0b`.
- The type byte on `fa0b`: 4 in one client, 2 in the other.
- Swing's mode command: the value is 1 byte or 4.
- Which models take which commands.

**Not known**

- Which commands each model and firmware accepts.
- The right emergency channel for each model.
- What the drone does when the link drops in flight.
- The file protocol for photos.
- Which factory name belongs to which Airborne model.

## References

- [pyparrot](https://github.com/amymcgovern/pyparrot)
- [node-rolling-spider](https://github.com/voodootikigod/node-rolling-spider)
- [Rolling Spider user guide](https://www.parrot.com/assets/s3fs-public/2021-09/rolling-spider_user-guide_uk.pdf)
- [FreeFlight Mini for iOS](https://apps.apple.com/us/app/freeflight-mini/id1137022728)
