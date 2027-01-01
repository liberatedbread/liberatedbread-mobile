# Wonder Workshop Dash, Dot and Cue

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Wonder Workshop
> **Manufacturer Status**: Active

## Overview

Toy robots that drive, light up and make sounds. They take short commands over Bluetooth LE and send sensor data.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Switch the robot on and connect. No code is needed.

## Pairing

None.

## Protocol Summary

Write a command byte and its values to `af230002-879d-6186-1f49-deca0e85d9c1`:

| Byte | Meaning |
|---|---|
| `02` | drive, `02 00 00 00` stops |
| `03`, `0b`, `0c`, `0d` | colour of chest, left ear, right ear, top |
| `06`, `07` | turn and tilt the head |
| `08`, `09` | eye brightness and pattern |
| `18` | play a sound |
| `23` | move a set distance |

Sensor data comes from `af230003…`, and on Dash and Cue also from `af230006…`.

## How sure are we?

- **Good:** Lights, head, sounds and driving on Dash and Dot.
- **Good:** The service and characteristics, which are also in the maker's library.
- **Maybe:** Cue probably takes the same commands.
- **Maybe:** One sensor bit is read both as a bump and as a clap.
- **Not known:** Whether Cue takes the same command bytes.
- **Not known:** The scale of the motion and distance values.
- **Not known:** The battery level.
- **Not known:** Factory reset.

See `device-specs/devices/wonder-workshop-robots.yaml` for the full spec.
