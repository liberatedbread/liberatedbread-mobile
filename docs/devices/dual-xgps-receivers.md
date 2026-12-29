# Dual XGPS150A and XGPS160 GPS Receivers

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (RFCOMM, SPP)
> **Manufacturer**: Dual Electronics
> **Manufacturer Status**: Active

## Overview

Pocket GPS receivers. They send standard NMEA text over a Bluetooth serial port, mixed with
battery and settings messages. Reading a position needs no command.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, ordinary pairing |
| Method | `bt_classic_pairing` |
| Confidence | medium (Dual's SDK and manual, not tried) |

On the XGPS150A, slide the mode switch towards the USB connector for Android, Windows or
macOS. Hold the power button for about 3 seconds, then pair.

## Pairing

If the host asks for a code, use `0000` or `1234`. It reconnects to the last host by itself, so
turn that one's Bluetooth off to pair another. An independent iPhone app cannot open the serial
port.

## Protocol Summary

Tell messages apart by their first byte:

| First byte | Message |
|---|---|
| `$` | NMEA line: GGA, RMC, GSA or GSV |
| `@` | Nine bytes. Bytes 1-2, high byte first, × 0.0064453125 are battery volts |
| `X` | Settings, after sending `Q000` and a new line |
| `88` | Binary message |

See `device-specs/devices/dual-xgps-receivers.yaml` for the full spec.
