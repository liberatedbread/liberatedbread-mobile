# Magicshine SeeMee Radar Tail Lights

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Magicshine
> **Manufacturer Status**: Active

## Overview

Newer Magicshine tail lights, head lights and radars. A client can switch the radar and the two sensors, and read cars behind, temperature and battery. How to change the light itself was not found.

!!! warning "Safety"
    Turning a bike light off while riding in the dark is dangerous. Ask before switching it off, and check the light itself and not only the app.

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

Every switch takes the same message: `04 a0 <number> 01` is on, and off ends in `00`. Only the
characteristic differs.

A radar report lists five cars of 3 bytes each from byte 1: distance in meters, angle and speed.

| Service | Characteristic | Use |
|---|---|---|
| `1c922c62-cfa9-4b31-83c2-d2f91812e86f` | `1c922c63-cfa9-4b31-83c2-d2f91812e86f` | Light sensor state |
| `1c922c62-cfa9-4b31-83c2-d2f91812e86f` | `1c922c64-cfa9-4b31-83c2-d2f91812e86f` | Light sensor switch |
| `1c922c62-cfa9-4b31-83c2-d2f91812e86f` | `1c922c66-cfa9-4b31-83c2-d2f91812e86f` | Movement sensor state |
| `1c922c62-cfa9-4b31-83c2-d2f91812e86f` | `1c922c69-cfa9-4b31-83c2-d2f91812e86f` | Movement sensor switch |
| `1c922c62-cfa9-4b31-83c2-d2f91812e86f` | `1c922c67-cfa9-4b31-83c2-d2f91812e86f` | Radar reports |
| `1c922c62-cfa9-4b31-83c2-d2f91812e86f` | `1c922c6a-cfa9-4b31-83c2-d2f91812e86f` | Radar switch state |
| `1c922c62-cfa9-4b31-83c2-d2f91812e86f` | `1c922c6b-cfa9-4b31-83c2-d2f91812e86f` | Radar switch |
| `1c922c62-cfa9-4b31-83c2-d2f91812e86f` | `1c922c6d-cfa9-4b31-83c2-d2f91812e86f` | Lamp temperature |
| `180f` | `2a19` | Battery level |
| `1c92fe59-cfa9-4b31-83c2-d2f91812e86f` | | Firmware update |

| Command | Sent | What it does |
|---|---|---|
| `radar_on` | `04 a0 01 01` | Radar on. |
| `radar_off` | `04 a0 01 00` | Radar off. **Advanced.** |

## How sure are we?

The UUIDs, battery and temperature are clear in the app. The name list and the rest are less sure.

Not known yet:

- How to change the lamp itself.
- Unit of speed in a radar report.

See `device-specs/devices/magicshine-seemee.yaml` for the full spec.
