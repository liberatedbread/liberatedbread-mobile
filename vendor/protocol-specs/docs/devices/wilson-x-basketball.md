# Wilson X Connected Basketball

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Wilson (SportIQ sensor)
> **Manufacturer Status**: Unsupported

## Overview

A basketball with a sealed motion sensor. It streams acceleration; the phone decides if a shot went in.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low (not tried here) |

Spin the ball to wake it. Then connect.

## Pairing

None was seen in the app.

## Protocol Summary

Service `0000fa10-0000-1000-8000-00805f9b34fb`. Write the mode number to `fa12`, then subscribe to
`fa11`.

| Mode | Data |
|---|---|
| 1 | x, y, z as signed bytes, repeated |
| 6 | five 3-byte numbers, high byte first, then a counter |
| 10 | nine signed 16-bit numbers, high byte first, shifted right by 6: three groups of x, y, z |

## How sure are we?

- **Good:** The service, the mode write and the layouts of modes 1 and 6. They are plain in the app.
- **Good:** The ball advertises company number 0x012B (SportIQ) with its hardware and firmware numbers.
- **Maybe:** The result of the formulas has no confirmed unit.
- **Not known:** The advertised name.
- **Not known:** The physical unit of the stream.
- **Not known:** The scale of mode 10.
- **Not known:** How made shots look in the stream.

See `device-specs/devices/wilson-x-basketball.yaml` for the full spec.
