# SpeedyBee Flight Controllers (Bluetooth)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: SpeedyBee
> **Manufacturer Status**: Active

**Take the propellers off before connecting.** This link can start the motors.

## Overview

Flight controllers (F405 V4, F405 Wing, eFLY-BLE) whose Bluetooth chip passes the serial port
through. After a short unlock it carries MSP, a text console or MAVLink. The spec only reads,
and is identify-only. The F405 Mini is not confirmed.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from a public bridge, not tried) |

Some boards ask for a password, which is set in the SpeedyBee app.

## Pairing

None. The password, if there is one, is sent as plain text during the unlock.

## Protocol Summary

Service `0000abf0-0000-1000-8000-00805f9b34fb`:

| Characteristic | Use |
|---|---|
| `abf1` | Serial, to the board |
| `abf2` | Serial, from the board |
| `abf3` | Unlock |
| `abf4` | Unlock replies |

Write `02 00 08 03` to `abf3`. The reply `03 00 02 08 03` means no password. Then send a
client ID and `02 00 08 2d`, and talk MSP on `abf1`: `24 4d 3c 00 02 02` asks for the
firmware's name. Some boards say nothing until they get an MSP request.

See `device-specs/devices/speedybee-flight-controllers.yaml` for the full spec.
