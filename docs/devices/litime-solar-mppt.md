# LiTime and HQST Bluetooth solar chargers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: LiTime
> **Manufacturer Status**: Active

## Overview

Solar charge controllers with Bluetooth from LiTime, also sold by HQST. They report battery, load
and solar values and can switch the load output.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Nothing to set up. Connect and poll.

## Pairing

None.

## Protocol Summary

Service `ffe0`, characteristic `ffe1`, Modbus RTU, unit 1.

| Write | Use |
|---|---|
| `01 03 01 01 00 13 54 3b` | Read everything |
| `01 06 01 20 00 01 48 3c` | Load on |
| `01 06 01 20 00 00 89 fc` | Load off |
| `01 78 ff ff ff ff a0 54` | Factory settings (advanced) |

The answer has 43 bytes, high byte first. Battery voltage is at 5 in 0.1 V, current at 7 in
0.01 A, power at 9 in W and solar voltage at 19 in 0.1 V. Byte 27 is the load output (0 is off) and
byte 28 the charge state: 0 idle, 1 starting, 2 MPPT, 3 equalize, 4 boost, 5 float, 6 limited.

See `device-specs/devices/litime-solar-mppt.yaml` for the full spec.

## How sure are we?

The requests and most values come from one ESPHome project, and its sample answer adds up. The vendor
app uses the same requests, and gave the charge states, the load state and the fault bits. The load
energy of today is a guess. The name a controller advertises is
not known, so choose it by hand.

## References

- [litime_mppt_esphome](https://github.com/mavenius/litime_mppt_esphome)
