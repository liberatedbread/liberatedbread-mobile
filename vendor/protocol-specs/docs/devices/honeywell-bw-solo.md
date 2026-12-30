# Honeywell BW Solo Gas Detector

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Honeywell
> **Manufacturer Status**: Active

## Overview

A clip-on detector for one gas. A client can read the gas level, alarm, battery and status.

**Never use this to decide that air is safe.** Only the detector's own alarm counts. The link can
drop without warning.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Turn BLE on in the detector's settings; it is off by default, and not every BW Solo has it.
Turn it off again when it is not in use.

## Pairing

Required. Type the code from the detector's display into the phone.

## Protocol Summary

The name starts with `BW-Solo-`. Write to `3d115840` and listen on `f833d6c0`, both in service
`fc247940-6e08-11e4-80fc-0002a5d5c51b`.

| Send | Bytes |
|---|---|
| Open a session (firmware before 1.12) | `7b 41 00 07 40 a2 01 01 fb c0 7d` |
| Ask for the sensor | `7b 41 00 06 40 a1 01 3f fb 7d` |
| Ask for a reading | `7b 41 00 06 40 a0 01 b9 f8 7d` |

In a reading, byte 25 is the gas, 27-30 the value (float32, low byte first), 32 the alarm and 33
the unit. The two bytes before the final `7d` are a CRC-16. Newer firmware needs a longer session
message, described in the spec.

See `device-specs/devices/honeywell-bw-solo.yaml` for the full spec.
