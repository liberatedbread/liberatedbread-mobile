# LightMode Night Shift LED helmet kit

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: LightMode
> **Manufacturer Status**: Active

## Overview

LED strips for a motorcycle helmet. The controller takes short text commands such as `PATT 1007`
or `BRIT 040` on one characteristic.

To connect, press the button, then press and hold it at once. Let go when it flashes blue and green.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The button sequence is the only gate that the guide names.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `4fafc201-1fb5-459e-8fcc-c5c9c331914b` | Controller | service |
| `beb5483e-36e1-4688-b7f5-ea07361b26a8` | Text commands | write, notify |

See `device-specs/devices/lightmode-helmet.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, the characteristic and the name
- **Well supported**: the command words
- **Well supported**: the colour text, such as `OPTS 128100` for red, and the battery answer `POWR` and a number
- **Maybe**: the steps of the animation upload
- **Unknown**: The use of `VRFY` and `QUIT`.
- **Unknown**: The file format of stored animations.
- **Not tested**: none of this was run on a device by this project.
