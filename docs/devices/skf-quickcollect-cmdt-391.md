# SKF QuickCollect Vibration Sensor

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: SKF
> **Manufacturer Status**: Active

## Overview

A handheld sensor (CMDT 391) for checking bearings and motors. It streams vibration, enveloped
acceleration and temperature, and can capture a waveform.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Press the power button. The light blinks green until a client connects. The sensor switches off
after 15 minutes with nothing connected.

## Pairing

None found.

## Protocol Summary

Service `3b573694-2f4c-4ce8-abce-49a4b318d36e`. Turn on notifications on `81b4a718` and write
`04 01` to `769f4efe`; `04 00` stops. Each reading is 16 bytes, low byte first:

| Offset | Value |
|---|---|
| 0 | Velocity, mm/s RMS, float32 |
| 4 | Enveloped acceleration, gE, float32 |
| 8 | Temperature, °C, float32 |
| 12 | Bit 0 settled, bit 1 overloaded |

Wait for the settled bit before keeping a reading.

See `device-specs/devices/skf-quickcollect-cmdt-391.yaml` for the full spec.
