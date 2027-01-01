# BR and KY Bluetooth tyre pressure sensors

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Unknown (sold as Pecham, Bekubee and others)
> **Manufacturer Status**: Active

## Overview

Cheap valve cap sensors that advertise the name BR or KY. They broadcast pressure, temperature and
battery voltage.

A silent sensor looks the same as one out of range. Show how old each reading is.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | Exactly `BR` or `KY` |
| Service | `000027a5-0000-1000-8000-00805f9b34fb` |
| Confidence | medium (not tried by this project) |

Nothing to set up. Scan and decode.

## Pairing

None. Everything is broadcast.

## Protocol Summary

Put the two company bytes in front of the manufacturer data. Byte 1 is the voltage in tenths, byte
2 the temperature in °C, bytes 3 and 4 (high byte first) the absolute pressure in tenths of a psi.
Take off 14.5 psi for `BR` and 14.6 psi for `KY`. The last two bytes are a check.

See `device-specs/devices/br-ky-ble-tpms.yaml` for the full spec.

## How sure are we?

Two open decoders agree on the layout. The check bytes are not worked out here, and the maker is
not known.

## References

- [TPMS Advanced, an open Android app](https://github.com/VincentMasselis/TPMS-advanced)
- [tpms_ble, a Home Assistant decoder](https://github.com/bkbilly/tpms_ble)
