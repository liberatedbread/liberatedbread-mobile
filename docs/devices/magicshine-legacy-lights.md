# Magicshine Bike Lights (older Bluetooth models)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Magicshine
> **Manufacturer Status**: Active

## Overview

Older Magicshine bike lights. A client can read the battery and temperature, switch the sensors and replace the stored light steps.

!!! warning "Safety"
    Turning a bike light off while riding in the dark is dangerous. Ask before switching it off, and check the light itself and not only the app.

The name starts with M0, M1, M2 or M3 and a letter: `M1-B` is a front light, `M1-T` a rear light, `M1-H` a headlamp, `M1-F1` a flashlight. Names that start with `seemee` belong to newer lights, which speak another protocol.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

Frame: `de <length> <command> <content> <xor> ed`. One characteristic carries both directions.

| Service | Characteristic | Use |
|---|---|---|
| `ffe1` | `ffe0` | Requests and replies |

| Command | Sent | What it does |
|---|---|---|
| `get_type` | `de 06 a1 00 a7 ed` | Ask for the light type. |
| `get_battery` | `de 06 a4 00 a2 ed` | Ask for the battery level. |
| `get_info` | `de 06 ad 00 ab ed` | Ask for the name. |
| `get_brake_sensor` | `de 06 ab 00 ad ed` | Ask whether the movement sensor is on. |
| `get_light_sensor` | `de 06 ac 00 aa ed` | Ask whether the light sensor is on. |
| `brake_sensor_on` | `de 07 ae 01 ff 57 ed` | Movement sensor on. |
| `brake_sensor_off` | `de 07 ae 01 00 a8 ed` | Movement sensor off. |
| `light_sensor_on` | `de 07 af 01 ff 56 ed` | Light sensor on. |
| `light_sensor_off` | `de 07 af 01 00 a9 ed` | Light sensor off. |
| `clear_steps` | `de 07 a6 01 ef 4f ed` | Erase the stored light steps. **Advanced.** |

## How sure are we?

Read from the app, not seen on a light. The range of the level in a light step is not known.

See `device-specs/devices/magicshine-legacy-lights.yaml` for the full spec.
