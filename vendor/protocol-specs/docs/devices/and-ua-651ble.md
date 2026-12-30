# A&D UA-651BLE Blood Pressure Monitor

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: A&D Medical
> **Manufacturer Status**: Active

## Overview

An upper-arm cuff that uses the standard Bluetooth Blood Pressure service. Readings it could
not deliver are kept and sent the next time it connects.

Readings are a personal log. They are not a diagnosis or a basis for changing medication.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No account or app, but it must be paired |
| Method | `ble_direct` |
| Confidence | medium (from the manual and other people's clients, not tried) |

1. With the monitor off, hold START until `Pr` shows, then let go.
2. Connect and bond. Do this before anything else: a write before bonding drops the link.
3. Write the local time to `2a08`.
4. After each measurement, reconnect while it advertises and turn on indications on `2a35`.

## Pairing

Required. It remembers one phone or computer, and pairing a new one replaces it. No code was mentioned in any source.

## Protocol Summary

It advertises as `A&D_UA-651BLE_` and part of its address. Readings are on `2a35`, low byte
first, and arrive as `16`, systolic, diastolic, mean pressure, date and time, pulse and status.
A value of `0x07FF` means the measurement failed.

See `device-specs/devices/and-ua-651ble.yaml` for the full spec.
