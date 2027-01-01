# myQ Garage Hubs and Openers (Bluetooth)

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Chamberlain
> **Manufacturer Status**: Active

## Overview

Garage door hubs and openers used with the myQ app. The app uses Bluetooth for setup and for the newest accessories. The UUIDs are known, most messages are not.

!!! warning "Safety"
    These devices move a heavy door. Do not send guessed messages to them.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium (not tried by this project) |

the myQ app puts the device on the network.

1. Add the device in the myQ app.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `26d91a37-c279-4d0f-96a1-532ce41ce0f6` | `2c9aeec6-05fc-4204-974c-49541cce2b42` | Messages. Text that ends in `00` |
| `26d91a37-c279-4d0f-96a1-532ce41ce0f6` | `ad9dd28e-6bc9-42cd-a5c7-d8717d8a0c96` | Hub status, read and notify |
| `26d91a37-c279-4d0f-96a1-532ce41ce0f6` | `70b12f73-012d-426f-b941-cb4ce5b5ab99` | Product settings, read |

Look for the service to find a hub. Devices named `Lynx` are the app's Tend camera, not a garage hub.

## How sure are we?

The service, the status and the settings are clear in the app. The messages are not.

Not known yet:

- The commands, the answers and the status values.
- Session encryption.

See `device-specs/devices/myq-chamberlain.yaml` for the full spec.
