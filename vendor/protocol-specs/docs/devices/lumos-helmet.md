# Lumos Bike Helmets and Remote

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Lumos
> **Manufacturer Status**: Active

## Overview

Bike helmets with front, rear and turn lights, and their handlebar remote. The names and services are known; the light commands are not.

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

| Service | Characteristic | Use |
|---|---|---|
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | To the helmet |
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | From the helmet |
| `180f` | `2a19` | Battery level |
| `180a` | | Device information |

## How sure are we?

The services are in the app. That a helmet advertises the names is a guess. Nothing can be controlled yet.

Not known yet:

- The message frame.
- Which pattern numbers a helmet stores.

See `device-specs/devices/lumos-helmet.yaml` for the full spec.
