# DJI drones (Bluetooth)

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: DJI
> **Manufacturer Status**: Active

## Overview

DJI drones that the DJI Fly app can find over Bluetooth, to start the Wi-Fi link. This covers how to recognise the link and the message frame.

!!! warning "Never send commands to a drone that can take off."
    Take the propellers off before any test.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | low |

1. Turn the drone on and connect in the DJI app.

Use the vendor app.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

The advertisement carries company number `0x08AA` and then a model byte. In the app's list,
`8c`, `70` to `77` and `7a` to `7d` are drones.

Service `fff0`. The app writes to `fff5`, and sometimes to `fff3`, and listens on `fff4`.

The frame is probably the one that DJI uses on its other links:

| Byte | Meaning |
|---|---|
| 0 | `55` |
| 1–2 | Length (10 bits) and version (6 bits), low byte first |
| 3 | Checksum of bytes 0–2, CRC-8, start value `77` |
| 4, 5 | Sender, receiver |
| 6–7 | Number |
| 8 | Flags |
| 9, 10 | Command group, command |
| 11… | Data |
| last 2 | CRC-16, start value `3692` |

## How sure are we?

- **From the DJI Fly app:** the UUIDs and the advertisement. DJI GO 4 has no such code that we found.
- **Not known:** which model byte is which drone.
- **From open projects:** the frame. DJI uses it on many links. That it is also used here is likely but not proven.
- **Left out on purpose:** any command that arms or flies a drone.

See `device-specs/devices/dji-drones-ble.yaml` for the full spec.
