# Apera ZenTest pocket testers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Apera Instruments
> **Manufacturer Status**: Active

## Overview

Pocket testers for pH, ORP, conductivity, TDS, salinity and resistivity. One protocol covers the
whole 60-Z range.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | The serial number, starting `60` to `68` or `24` |
| Confidence | medium (not tried by this project) |

In measuring mode, hold the key the manual names until the Bluetooth symbol flashes. It stays on
once a client connects.

## Pairing

None was found.

## Protocol Summary

Subscribe to `0000ffe4-0000-1000-8000-00805f9b34fb` in service
`0000ffe0-0000-1000-8000-00805f9b34fb`. Write to `0000ffe9-0000-1000-8000-00805f9b34fb` in service
`0000ffe5-0000-1000-8000-00805f9b34fb`. Packets start with a letter.

| Packet | Meaning |
|---|---|
| `53` | Reading, 7 bytes |
| `47` | Settings, 15 bytes |
| `50`, `43` | pH and conductivity calibration |
| `56` | Firmware version |

In a reading, the low 12 bits of bytes 2 and 3 are the value plus 2000. Byte 1 says how many
decimals. The unit is in the top 4 bits of byte 2.

To change the mode write `4d` and the mode number. The settings packet can also erase a
calibration, so keep bytes 5 and 9 at 0.

See `device-specs/devices/apera-zentest.yaml` for the full spec.

## How sure are we?

The reading and settings layouts come from readable code in the vendor's app. Spotting a tester is
the weak part: its name is only a serial number and its services are stock ones. The battery scale
and what makes the meter send its settings are not known.

## References

- [Apera PH60-Z manual](https://aperainst.de/wp-content/uploads/2020/09/PH60-Z-EN.pdf)
