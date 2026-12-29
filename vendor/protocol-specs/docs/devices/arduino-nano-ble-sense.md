# Arduino Nano 33 BLE Sense (Science Journal)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Arduino
> **Manufacturer Status**: Active

## Overview

A small board with motion, climate, light and sound sensors (first version and Rev2). The spec
is for a board running Arduino's Science Journal firmware. Other sketches do not have this
service.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, but the board needs the Science Journal firmware |
| Method | `ble_direct` |
| Confidence | medium (Arduino's source, not tried) |

Boards sold in a Science Kit have the firmware. For others, load the ScienceKit example from
the Arduino_ScienceJournal library.

## Pairing

None.

## Protocol Summary

It advertises `555a0002-0000-467a-9538-01f0652c74e8`. Each reading is a characteristic with its
own number in place of `0000`. Subscribe to get readings, low byte first.

| Number | Reading |
|---|---|
| `0011`, `0012`, `0013` | Acceleration g, rotation °/s, magnetic field µT: three floats |
| `0014`, `0015`, `0016` | Temperature °C, pressure kPa, humidity %: one float |
| `0017` | Proximity, 32-bit, 0 near to 255 far |
| `0018` | Red, green, blue and clear, 32-bit counts |
| `0019` | Sound level, 16-bit, not decibels |
| `0020` | 1024 / pin A0 reading, float, not ohms |

See `device-specs/devices/arduino-nano-ble-sense.yaml` for the full spec.
