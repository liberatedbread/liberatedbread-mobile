# Favero Assioma Power Meter Pedals

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Favero Electronics
> **Manufacturer Status**: Active

## Overview

Pedals that measure power and cadence through the standard Bluetooth Cycling Power service.
They also send ANT+. Calibration, crank length and updates are left to the Favero app.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, but use the Favero app once to activate them and set the crank length |
| Method | `ble_direct` |
| Confidence | medium (from the manual and the Bluetooth standard, not tried) |

Turn the cranks at least ten times to wake the pedals, then connect. If they do not show up,
something else may be connected: older models take one connection and PRO models up to three.

## Pairing

None needed.

## Protocol Summary

The name starts with `ASSIOMA`. `2a63` sends flags, then power in watts as a signed 16-bit
number, low byte first. Balance, torque and crank turns follow when their flags are set.
Cadence is the change in crank turns × 60 / the change in time.

See `device-specs/devices/favero-assioma.yaml` for the full spec.
