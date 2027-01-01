# Zepp sports sensors (Zepp 1 and Zepp 2)

> **Status**: Spec Available (untested)
> **Protocol**: BLE (Zepp 2), Bluetooth Classic (Zepp 1)
> **Manufacturer**: Zepp Labs
> **Manufacturer Status**: Abandoned

## Overview

Motion sensors for golf, baseball and tennis. The vendor left this market. The packets are known, the swing data is not.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Zepp 2: press the button, scan for service `fee9` or the Nordic serial service, and connect. Other products use these services too, so check the name with the user. The address prefix `00:04:3E` belongs to Zepp 1 only. Zepp 1: hold the button for 4 seconds and pair in the phone's settings.

## Pairing

Zepp 1 stays with one phone until you remove it there.

## Protocol Summary

Every packet is `aa 55`, a type, a zero, a register number, data, and the letters `ZEPP`. It has
16 or 168 bytes and no checksum.

`aa 55 01 00 28 ff 00 00 00 00 00 00 5a 45 50 50` asks for the battery. The answer has type `11`,
register `28` and the battery in byte 8.

## How sure are we?

- **Good:** The packet shape and the register commands. Both the sending and the receiving code were read.
- **Maybe:** The battery byte is probably a percentage, but the app's log calls it a voltage.
- **Maybe:** The app uses 6e400002 for both directions, which is unusual.
- **Not known:** The motion data inside a swing.
- **Not known:** Whether the battery byte is a percentage.
- **Not known:** The advertised name.

See `device-specs/devices/zepp-play-sensors.yaml` for the full spec.
