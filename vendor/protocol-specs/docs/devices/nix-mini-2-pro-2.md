# Nix Mini 2 and Pro 2 Color Sensors

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Nix Sensor
> **Manufacturer Status**: Active

## Overview

Small sensors that measure the colour of a surface. A client lights the lamp, asks for a scan and
turns the raw numbers into a colour with calibration numbers stored in the sensor.

The Mini 3 and Spectro models use another service and are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Hold the sensor flat on the surface and connect.

## Pairing

None found.

## Protocol Summary

Names are exactly `Nix Mini 2`, `Nix Pro 2` and so on. The service is
`bebc4000-c4ba-e4a6-4422-dbb176d3a537`.

1. Wait for `bebc4005` to report 1.
2. Write `ff` to `bebc4003` to light the lamp.
3. Write `ff` to `bebc4001` to scan.
4. Read the eight bytes that arrive on `bebc4002`.
5. Write `00` to `bebc4003` to switch the lamp off.

The colour formula is in the spec. The battery value is not a percentage; the spec has the table.

See `device-specs/devices/nix-mini-2-pro-2.yaml` for the full spec.
