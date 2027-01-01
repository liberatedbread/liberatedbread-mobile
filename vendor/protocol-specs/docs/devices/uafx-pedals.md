# UAFX guitar pedals

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Universal Audio
> **Manufacturer Status**: Active

## Overview

UAFX pedals use Bluetooth for their app. This page tells how to recognise a pedal and
how its messages are built. Messages are Protobuf, and each setting has a path. Only a few
paths are listed in the spec.

Machine-readable spec: `device-specs/devices/uafx-pedals.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

1. Press the PAIR button on the pedal.
2. Scan for the service and check the last byte of the manufacturer data.
3. Connect, make a bond and read the MTU characteristic.

**Factory reset**: in the UAFX Control app, open the pedal's settings and choose Reset Pedal. This deletes the presets on the pedal.

## How sure are we?

- **Well supported:** the UUIDs, the advertisement, the two ways of sending data and the message layout, all from the app.
- **Less sure:** whether the pedal refuses a client without a bond.
- **Not listed:** the paths and ranges of most settings.
