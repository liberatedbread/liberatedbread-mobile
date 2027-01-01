# Polar heart rate sensors

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Polar
> **Manufacturer Status**: Active

## Overview

Chest straps and arm bands. All of them give the heart rate in the standard way. H10, OH1 and Verity Sense also stream raw signals, such as ECG or motion, through a service by the maker.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

Reading the heart rate needs no bond in common use. The sources do not settle whether the raw streams need one. A strap must be worn, or its contacts wetted, before it wakes.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000180d-0000-1000-8000-00805f9b34fb` | **Heart rate** | |
| `00002a37-0000-1000-8000-00805f9b34fb` | Heart rate measurement | notify |
| `0000180f-0000-1000-8000-00805f9b34fb` | **Battery** | |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery level | read, notify |
| `fb005c80-02e7-f387-1cad-8acd2d8df0c8` | **Raw signals** | |
| `fb005c81-02e7-f387-1cad-8acd2d8df0c8` | Stream control | read, write, indicate |
| `fb005c82-02e7-f387-1cad-8acd2d8df0c8` | Stream data | notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `ecg_settings` | `01 00` | Ask for the ECG options. |
| `start_ecg` | `02 00 00 01 82 00 01 01 0e 00` | Start the ECG at 130 Hz and 14 bits. H10 only. |
| `stop_ecg` | `03 00` | Stop the ECG. |
| `accelerometer_settings` | `01 02` | Ask for the motion options. |
| `start_accelerometer` | `02 02 00 01 c8 00 01 01 10 00 02 01 08 00` | Start motion at 200 Hz, 16 bits, 8 g. Ask for the options first, because other sensors have other rates. |
| `stop_accelerometer` | `03 02` | Stop motion. |
| `start_beat_intervals` | `02 03` | Start beat intervals on an optical sensor. The first data takes about 25 seconds. |
| `stop_beat_intervals` | `03 03` | Stop beat intervals. |

The full machine-readable spec is `device-specs/devices/polar-heart-rate-sensors.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- UUIDs, commands and frame layouts, from the maker library.

**Maybes**:

- The example start values suit the H10. Other sensors may refuse them.

**Not known**:

- The layout of stored recordings is in the maker library and was not copied here.

## References

- [polar-ble-sdk](https://github.com/polarofficial/polar-ble-sdk)
- [FCC Polar filings](https://fccid.co/fcc/INW4J)
