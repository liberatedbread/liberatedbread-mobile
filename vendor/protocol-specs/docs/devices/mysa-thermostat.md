# Mysa Smart Thermostats (Bluetooth setup)

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Mysa
> **Manufacturer Status**: Active

## Overview

Wall thermostats for electric heating. Bluetooth is only for setup. Normal control goes through the Mysa cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (not tried by this project) |

The app sends the Wi-Fi details over Bluetooth, and a client can do the same. The thermostat must show its
Bluetooth icon.

1. Turn on notifications on the setup status characteristic and write `20`. Wait for `20`.
2. Write `21`, a length byte and the network name in base64. Wait for `21`.
3. Write `22`, a length byte and the password in base64. Wait for `22`.
4. Write `2f`. `41` means it has joined, `42` that it failed. WPA3-only networks do not work.

**Factory reset**: hold both arrows until the 10-second countdown ends and a smile shows.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `4d790000-7361-5769-4669-436f6e666967` | `4d790001-7361-5769-4669-436f6e666967` | Setup message |
| | `4d790002-7361-5769-4669-436f6e666967` | Setup status |
| | `4d790003-7361-5769-4669-436f6e666967` | Identify |
| `4d790000-7361-2053-5349-442b52535349` | `4d790001-7361-2053-5349-442b52535349` | Network |
| | `4d790002-7361-2053-5349-442b52535349` | Network count |
| `ecaa050b-0da4-e394-d64c-5d08e47cb41d` | | File transfer, for updates |

## How sure are we?

The setup messages and the network list were read from the app's code. Not seen on a thermostat.

Not known yet:

- What the identify number means.
- Any local control.

See `device-specs/devices/mysa-thermostat.yaml` for the full spec.
