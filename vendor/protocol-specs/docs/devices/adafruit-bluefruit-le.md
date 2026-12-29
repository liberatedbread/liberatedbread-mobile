# Adafruit Bluefruit LE

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Adafruit
> **Manufacturer Status**: Active

## Overview

Bluetooth modules and boards for hobby projects: the UART and SPI Friend, Shield, Micro, and
the 32u4 and M0 Feathers. They pass bytes between a phone and the project. What those bytes do
depends on the sketch; this spec has the controller packets that Adafruit's app sends.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, but the board needs a sketch that uses the UART |
| Method | `ble_direct` |
| Confidence | medium (Adafruit's guides and source, not tried) |

To reset a module's settings, hold its DFU button (or connect the DFU pin to ground) for more
than 5 seconds, until the lights blink.

## Pairing

None.

## Protocol Summary

The service is Nordic's UART, `6e400001-b5a3-f393-e0a9-e50e24dcca9e`. Write to `6e400002` and
listen on `6e400003`. Other products use this service, so find the board by its name, `Adafruit
Bluefruit LE` unless changed.

| Packet | Bytes |
|---|---|
| Button | `!B`, `'1'`-`'8'`, `'1'` pressed or `'0'` let go |
| Colour | `!C`, red, green, blue |
| Phone sensors | `!A`, `!G`, `!M`, `!Q` or `!L`, then 32-bit floats, low byte first |

Each ends with a checksum: 0xff minus the low byte of the sum of the bytes before it. Button 1
pressed is `21 42 31 31 3a`.

See `device-specs/devices/adafruit-bluefruit-le.yaml` for the full spec.
