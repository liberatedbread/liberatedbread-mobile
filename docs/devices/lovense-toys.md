# Lovense Toys

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Lovense
> **Manufacturer Status**: Active

## Overview

Bluetooth toys that take plain text commands ending in a semicolon. The maker's own phone and PC apps also offer a documented control API on the home network.

!!! warning "Safety"
    These commands start motors in a toy worn on or in the body. Only use them with the consent of the wearer, start low, and keep stop within reach. What the toy does when the link drops was not established.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

1. Switch the toy on.
2. Connect, find the service whose UUID ends -4bd4-bbd5-a6920e4c5653, turn on notifications and send DeviceType;

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

Send ASCII text ending in `;`, for example `Vibrate:10;`. Levels are 0 to 20.

Each model has its own service UUID: its model code in ASCII, then `0001-0023-4bd4-bbd5-a6920e4c5653`. Write to `...0002`, listen on `...0003`.

**On the network**, the Lovense app on a phone or PC takes JSON at `https://<address-with-dashes>.lovense.club:30010/command`, for example `{"command":"Function","action":"Vibrate:10","timeSec":5,"apiVer":1}`.

| Service | Characteristic | Use |
|---|---|---|
| `53300001-0023-4bd4-bbd5-a6920e4c5653` | `53300002-0023-4bd4-bbd5-a6920e4c5653` | Commands |
| `53300001-0023-4bd4-bbd5-a6920e4c5653` | `53300003-0023-4bd4-bbd5-a6920e4c5653` | Replies |
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | | Text control, older toys |
| `fff0` | | Text control, oldest toys |
| `1d14d6ee-fd63-4fa1-bfa4-8f47b42119f0` | | Firmware update |

| Command | Sent | What it does |
|---|---|---|
| `stop` | `Vibrate:0;` | Stop vibrating. |
| `vibrate_low` | `Vibrate:5;` | Vibrate at 5 of 20. **Advanced.** |
| `vibrate_medium` | `Vibrate:10;` | Vibrate at 10 of 20. **Advanced.** |
| `vibrate_high` | `Vibrate:20;` | Vibrate at 20 of 20. **Advanced.** |
| `vibrate` | `Vibrate:<level>;` | Vibrate at a level. **Advanced.** |
| `vibrate_motor_1` | `Vibrate1:<level>;` | First motor of a two-motor toy. **Advanced.** |
| `vibrate_motor_2` | `Vibrate2:<level>;` | Second motor. **Advanced.** |
| `rotate` | `Rotate:<level>;` | Rotate. Nora and Ridge. **Advanced.** |
| `change_rotation` | `RotateChange;` | Change the turning direction. **Advanced.** |
| `air_level` | `Air:Level:<level>;` | Hold the air pump at a level. Max. **Advanced.** |
| `thrust` | `Thrusting:<level>;` | Thrust. Gravity and the machines. **Advanced.** |
| `get_battery` | `Battery;` | Ask for the battery. The reply is the percent and a semicolon. |
| `get_type` | `DeviceType;` | Ask for the model. |
| `get_batch` | `GetBatch;` | Ask for the production batch. |
| `power_off` | `PowerOff;` | Switch the toy off. |
| `light_on` | `Light:on;` | Light on |
| `light_off` | `Light:off;` | Light off |

## How sure are we?

Good for vibration, battery and model, which the app and an open project share, and for the LAN API, which the maker documents. Model codes are a hint.

Not known yet:

- Which commands each model accepts.
- What the toy does when the link drops.

See `device-specs/devices/lovense-toys.yaml` for the full spec.
