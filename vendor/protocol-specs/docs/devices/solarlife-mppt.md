# SolarLife Bluetooth solar chargers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: SolarLife
> **Manufacturer Status**: Active

## Overview

Small solar charge controllers with Bluetooth from SolarLife. They report battery, load and solar
values and can switch the load output.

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

Service `ff00`, notifications on `ff01`, writes to `ff02`, Modbus RTU, unit 254.

| Write (CRC follows) | Use |
|---|---|
| `fe 04 30 30 00 29` | Read everything |
| `fe 05 01 0e 00 ff` | Load on |
| `fe 05 01 0e 00 00` | Load off |

A register is at byte `3 + 2 × (register − 0x3030)`, high byte first. 32-bit numbers have the low
half first.

| Register | Value |
|---|---|
| `0x3045` | Battery percent |
| `0x3046`, `0x3047` | Battery voltage and current, 0.01 |
| `0x304E`, `0x3050` | Solar voltage and power, 0.01 |
| `0x3052` | Solar energy today, 0.01 kWh |

See `device-specs/devices/solarlife-mppt.yaml` for the full spec.

## How sure are we?

Everything comes from one ESPHome project. The command to turn the load on does not follow the Modbus
standard, so try it with care. The name a controller advertises is not known.

## References

- [litime_mppt_esphome](https://github.com/mavenius/litime_mppt_esphome)
