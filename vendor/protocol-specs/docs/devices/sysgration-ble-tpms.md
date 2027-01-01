# Sysgration Bluetooth tyre pressure sensors

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Sysgration
> **Manufacturer Status**: Active

## Overview

Tyre pressure sensors that broadcast pressure and temperature. One kind hides the reading in
iBeacon numbers. The other is the common valve cap sensor sold as ZEEPIN, TP630 and others.

A silent sensor looks the same as one out of range. Show how old each reading is.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Beacon UUID | `b54adc00-67f9-11d9-9669-0800200c9a66`, `…67` or `…6a` |
| Valve cap service | `0000fbb0-0000-1000-8000-00805f9b34fb`, company `0x0100` |
| Confidence | medium (not tried by this project) |

Nothing to set up. Scan and decode.

## Pairing

None. Everything is broadcast.

## Protocol Summary

**Beacon.** The major number is the sensor ID. The high byte of the minor number holds the temperature and the low byte holds the pressure in steps of 2.5 kPa.

| UUID ends | Temperature | Extra |
|---|---|---|
| `66` | low 7 bits − 40 | |
| `67` | low 6 bits × 2 − 40 | bit 6 adds 256 to the pressure number |
| `6a` | low 6 bits × 3 − 40 | bit 6 adds 256 to the pressure number |

The largest temperature value means a low battery and the one below it a faulty sensor.

**Valve cap.** 16 bytes: wheel, `ea ca`, three ID bytes, pressure (32 bits, 0.001 kPa), temperature (32 bits, 0.01 °C), battery percent, alarm. Low byte first.

See `device-specs/devices/sysgration-ble-tpms.yaml` for the full spec.

## How sure are we?

The `66` beacon is decoded the same way by two vendor apps. The `67` and `6a` scales come from
one. Three open projects agree on the valve cap frame, but only one of them names Sysgration as
its maker.

## References

- [TPMS Advanced, an open Android app](https://github.com/VincentMasselis/TPMS-advanced)
- [BLE-TPMS, an ESP32 reader](https://github.com/ra6070/BLE-TPMS)
