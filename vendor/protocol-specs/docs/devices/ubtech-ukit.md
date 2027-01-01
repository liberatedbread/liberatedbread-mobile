# UBTECH uKit and Jimu

> **Status**: Identify-only (untested)
> **Protocol**: BLE and Classic
> **Manufacturer**: UBTECH
> **Manufacturer Status**: Active

## Overview

uKit and Jimu are building sets with motors and a Bluetooth controller. This page tells
how to recognise the two generations and where they send data. The frames are known, and
the spec has them, but not what most messages contain.

Machine-readable spec: `device-specs/devices/ubtech-ukit.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

!!! warning
    Robots move when they get a command.

1. Switch the controller on.
2. Connect to a device whose name starts with uKit2_ and subscribe to 55425403.

## How sure are we?

- **Well supported:** the names and UUIDs, from the app.
- **Less sure:** that every older controller accepts both Classic and the serial service. The app tries several ways.
- **Well supported:** the two frames and their checks, from the app.
- **Not known:** the content of most messages.

## References

- [uKitExplore library](https://github.com/UBTEDU/uKitExplore-library): The maker's
  Arduino library for a related controller. It does not describe the Bluetooth messages.
