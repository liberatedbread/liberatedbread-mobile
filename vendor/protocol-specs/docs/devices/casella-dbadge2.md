# Casella dBadge2 Noise Dosimeter

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Casella
> **Manufacturer Status**: Active

## Overview

A noise meter worn at work. It broadcasts its main levels, dose and run time, so an app only
has to listen. Connecting adds every other level, octave bands, and starting and stopping a run.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Switch it on. If nothing shows up, select Bluetooth in its configuration menu.

## Pairing

None found.

## Protocol Summary

Readings are in manufacturer data with company ID `0x02CD`. Offsets include those two bytes,
numbers are low byte first, and levels are in tenths of a dB.

| Offset | Value |
|---|---|
| 6, 7, 8 | Run time: hours, minutes, seconds |
| 9 | Bits 0-1: 0 stopped, 1 running, 2 paused |
| 10 | Top two bits pick the layout: 01 LAeq, 10 LAVG |
| 11 | LAeq, or the dose in tenths of a percent |
| 25 | Battery |

Over a connection the messages are text, such as `<19()>` to ask whether a run is going.
Stopping or pausing cuts short somebody's exposure record.

See `device-specs/devices/casella-dbadge2.yaml` for the full spec.
