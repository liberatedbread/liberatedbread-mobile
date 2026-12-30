# Pantelligent Smart Frying Pan

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Pantelligent (CircuitLab, Inc.)
> **Manufacturer Status**: Shut down

## Overview

A 12-inch frying pan that reports its own temperature over Bluetooth. The company
is gone and so is the app, but the pan never needed a server: a client that reads
the temperature brings back the useful part. It has no heater and cannot change the
stove.

The sensor reads the pan, not the food. The manual says never to put the pan in an
oven or under a broiler.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Power | Two AAA cells in the handle |
| Advertised name | Not known; scan for the service |
| Confidence | medium (from the vendor's app, not tried) |

Hold the phone against the side of the handle and connect. With several pans in
range the vendor's app takes the strongest signal. No reset was found.

## Pairing

None. The app never asks to pair.

## Protocol Summary

Service `66f90001-b79e-455a-a26b-37e484d3203b`. Numbers are little-endian.

| Characteristic | Use | Value |
|---|---|---|
| `66f90002` | Temperature (notify) | Signed 16-bit, divided by 32, °C |
| `66f90003` | Battery (read) | 16-bit millivolts |
| `66f90005` | Counter (write) | One byte: 1, 2, 3… every 5 seconds |

- `90 01` is 12.5 °C and `20 03` is 25 °C.
- 32767 means the sensor is disconnected and −32768 probably means it is shorted. Check
  for both before converting. The vendor's app reads the value as unsigned, so its
  shorted check never fires; read it as signed.
- What the pan does if the counter stops is not known, so keep sending it.

See `device-specs/devices/pantelligent.yaml` for the full spec.

## References

- [User manual](https://archive.org/details/manualzilla-id-5642898)
