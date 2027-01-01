# WYBOT pool robots

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Wybotics
> **Manufacturer Status**: Active

## Overview

Cordless pool cleaners that take commands over Bluetooth LE. Wi-Fi control goes through the vendor's server and is not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

None for Bluetooth. Wi-Fi details can be sent over Bluetooth, but the password goes in the clear.

## Pairing

None. Anyone in range can send commands.

## Protocol Summary

On a DS20 dock write to `ee01` and listen on `ff01`. Robots without a dock use service `1000`
with `1001` and `1002`.

`aa 55 | command (2, high byte first) | length (2, low byte first) | data | checksum`

The checksum is the sum of every byte before it.

| Frame | Meaning |
|---|---|
| `aa 55 00 04 04 00 00 04 01 03 0f` | Start |
| `aa 55 00 04 04 00 00 04 01 01 0d` | Stop |
| `aa 55 00 04 04 00 0b 04 01 01 18` | Return to dock |

A robot that sits on its dock ignores start.

## How sure are we?

- **Good:** Start, stop, return and modes through a DS20 dock. They were captured and tried by the open client's author.
- **Good:** The checksum. It fits every captured frame.
- **Maybe:** Robots without a dock probably take the same frames on service 1000.
- **Not known:** Whether robots without a dock take the same frames.
- **Not known:** Any factory reset.

See `device-specs/devices/wybotics-pool-robot.yaml` for the full spec.
