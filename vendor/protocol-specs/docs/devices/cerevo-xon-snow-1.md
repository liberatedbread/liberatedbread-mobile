# Cerevo XON SNOW-1 Snowboard Bindings

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Cerevo
> **Manufacturer Status**: Abandoned

## Overview

Snowboard bindings from 2015 that measure weight on four points of each foot, board flex
and motion. Cerevo dropped the product and withdrew the app. The left and right bindings
are separate Bluetooth devices.

The facts come from reading the Android app. This project has not tried them on a device.

Machine-readable spec: `device-specs/devices/cerevo-xon-snow-1.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `SNOW-1_L` and `SNOW-1_R` |
| Passphrase protection | not_applicable (no network) |
| Confidence | low (app review only) |

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Not known |
| Bonding | Not known |

## Readings

All are notifications in the service `58952982-3c22-4a8c-b826-5f50eb52f1fb`. Only the last
four digits of the address differ.

| Characteristic | Content | Size |
|---|---|---|
| `…f1fc` | Weight: right front, left front, right back, left back | 17 bytes |
| `…f1fe` | Flex, two values | 11 bytes |
| `…f1ff`, `…f202`, `…f203` | Accelerometer, gyroscope, magnetometer | 11 bytes |

Each ends with a time: seconds since 1970, big-endian, and one byte for the fraction. Write
the same five bytes to `…f201` to set the clock.

The numbers are raw. The app turns them into weights with a calibration for each rider,
which is not described here.

## Settings

Service `e7cb5f6a-e8be-47b1-b75b-12c716d567a1`:

| Characteristic | Values |
|---|---|
| `…67a2` | Flashing lights: `01` on, `00` off |
| `…67a3` | Rider weight, 50 to 100 |
| `…67a4` | Turn off after 15 minutes: `0f` on, `00` off |

## References

- Research note: `research-notes/xon-snow-1.md`, with the app version and its hash
