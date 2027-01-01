# WARN HUB Wireless Receiver and ZEON XP

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: WARN Industries
> **Manufacturer Status**: Active

## Overview

A Bluetooth receiver for WARN winches. It runs the winch and reports voltage, temperature, load and plow state.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Plug the receiver into the winch. A slow yellow flash means it waits for a phone; green means connected.

## Pairing

The receiver bonds. Hold its button for 10 seconds to make it forget the phone, then forget it on the phone too.

## Protocol Summary

Service `329b0100-f7f0-11e8-8274-0050c249ffff`. Write one byte to `329b0111-…`:

| Byte | Meaning |
|---|---|
| `00` / `01` / `02` | Stop, wind in, wind out. Repeat a movement byte every 200 ms while it is wanted, then send stop |
| `14` / `15` / `16` | The same on a VR EVO |
| `03` / `07` | Winch mode, plow mode |
| `04` / `05` / `06` | Plow: stop, raise, lower |
| `40` | Release the clutch |

`329b01fc-…` holds all readings. Voltage is bytes 0-1 in millivolts, little endian.
Temperature is bytes 2-3, little endian: value / 32 - 273, in °C.

## How sure are we?

- **Good:** UUIDs, command bytes, and the voltage and temperature scales. They are plain in the app.
- **Maybe:** The load byte is probably a percentage.
- **Not known:** Whether the winch stops when Bluetooth drops, or when the repeated bytes end.
- **Not known:** The unit of the load byte.
- **Not known:** The layout of the light characteristic.

See `device-specs/devices/warn-winch-hub.yaml` for the full spec.
