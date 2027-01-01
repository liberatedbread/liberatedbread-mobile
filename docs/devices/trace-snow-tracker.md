# Trace Snow and Surf Tracker

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: AlpineReplay (Trace)
> **Manufacturer Status**: Abandoned

## Overview

A puck that records skiing, snowboarding and surfing. The server behind its app is gone.

This spec lets a client recognise the tracker, names its characteristics and describes the
recordings its app keeps on the phone.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low (not tried here) |

1. Turn the tracker on.
2. Connect to the name `Trace` and look for the service.

## Pairing

Not studied.

## Protocol Summary

Service `0000a100-8501-11e3-ba12-0002a5d5c51b`, with characteristics `a101` to `a122` for status,
battery, files, speed, GPS and more. The spec lists them all. Do not write to them: `a105` clears
the recordings and `a110` restarts the tracker.

Recordings are `.arz` files: a ZIP with `.gps` and `.acc` text. In the `.gps` file an `H` line is a
full point and a `D` line is a point relative to the last `H`.

## How sure are we?

- **Good:** the recording layout. It comes from a working open-source converter.
- **From the app only:** the characteristics and their names. What the bytes mean is not known.
- **A guess:** that the tracker advertises its service, and that recordings leave it over the
  Bluetooth serial port.

See `device-specs/devices/trace-snow-tracker.yaml` for the full spec.
