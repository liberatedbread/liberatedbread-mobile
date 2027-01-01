# Magicshine Velo Link Bike Lights

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Magicshine
> **Manufacturer Status**: Active

## Overview

Newer Magicshine bike lights that use the app's Velo Link messages: on and off, brightness, colour temperature, battery and temperature.

!!! warning "Safety"
    Turning a bike light off while riding in the dark is dangerous. Ask before switching it off, and check the light itself and not only the app.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

1. Connect, turn on notifications on 0000ff02 and ask for the battery.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

Frame: `aa 02 <length> 01 01 01 10 <payload> <crc>`. The payload names a type, a message number, a group, an item and a value.

| Service | Characteristic | Use |
|---|---|---|
| `00000008-50d8-a2dc-4723-16028b388895` | `0000ff01-50d8-a2dc-4723-16028b388895` | Requests |
| `00000008-50d8-a2dc-4723-16028b388895` | `0000ff02-50d8-a2dc-4723-16028b388895` | Replies |

| Command | Sent | What it does |
|---|---|---|
| `light_on` | `aa 02 06 01 01 01 10 20 01 01 01 01 01 49 e7` | Light on. |
| `light_off` | `aa 02 06 01 01 01 10 20 01 01 01 01 00 68 f7` | Light off. |
| `brightness_25` | `aa 02 06 01 01 01 10 20 01 01 03 01 19 10 1a` | Brightness 25%. |
| `brightness_50` | `aa 02 06 01 01 01 10 20 01 01 03 01 32 19 8f` | Brightness 50%. |
| `brightness_75` | `aa 02 06 01 01 01 10 20 01 01 03 01 4b a7 60` | Brightness 75%. |
| `brightness_100` | `aa 02 06 01 01 01 10 20 01 01 03 01 64 2a b5` | Brightness 100%. |
| `get_light` | `aa 02 05 01 01 01 10 10 01 01 01 00 7a c3` | Ask whether the light is on. |
| `get_brightness` | `aa 02 05 01 01 01 10 10 01 01 03 00 18 a5` | Ask for the brightness. |
| `get_color_temperature` | `aa 02 05 01 01 01 10 10 01 01 02 00 29 96` | Ask for the colour temperature. |
| `get_battery` | `aa 02 05 01 01 01 10 10 01 02 01 00 2a 9a` | Ask for the battery level. |
| `get_temperature` | `aa 02 05 01 01 01 10 10 01 09 01 00 db 6a` | Ask for the lamp temperature. |
| `get_firmware` | `aa 02 05 01 01 01 10 10 01 00 05 00 8e 38` | Ask for the firmware version. |

## How sure are we?

Read from the app, not seen on a light. The app also has a client sign-in step, and we do not know which lights insist on it.

Not known yet:

- Which retail lights use these messages.
- Whether a client must sign in first. The app has such a step.

See `device-specs/devices/magicshine-velo-link.yaml` for the full spec.
