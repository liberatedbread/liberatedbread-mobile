# BBC micro:bit

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Micro:bit Educational Foundation
> **Manufacturer Status**: Active

## Overview

A small programmable board for schools (V1 and V2). The program on it decides which Bluetooth
services exist, so any of them may be missing. The micro:bit Radio blocks are a different
system and are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, but the board needs a program with Bluetooth services |
| Method | `ble_direct` |
| Confidence | medium (official documentation, not tried) |

In MakeCode, add the Bluetooth extension and start the services you want.

## Pairing

The program decides whether it is needed. To pair, hold A and B, press and release reset, and
keep holding until `PAIRING MODE` scrolls by. If the phone asks for a code, press A and read it
off the display. One client can connect at a time.

## Protocol Summary

UUIDs are `e95dXXXX-251d-470a-a062-fa1922dfa9a8`. Numbers are low byte first.

| Characteristic | Data |
|---|---|
| `ca4b` accelerometer | Three signed 16-bit values, 0.001 g |
| `9715` bearing | 16-bit degrees |
| `da90`, `da91` buttons | 0 released, 1 pressed, 2 long press |
| `7b77` LEDs | Five bytes, top row first, bit 4 on the left |
| `93ee` text | Up to 20 bytes to scroll |
| `9250` temperature | Signed byte, °C |

The UART service is the usual `6e400001-b5a3-f393-e0a9-e50e24dcca9e`, but its directions are
swapped: write to `6e400003` and listen on `6e400002`.

See `device-specs/devices/bbc-microbit.yaml` for the full spec.
