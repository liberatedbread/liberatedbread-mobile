# CORE body temperature sensor

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: greenTEG
> **Manufacturer Status**: Active

## Overview

A small sensor worn on a heart rate strap. It estimates core body temperature and sends it over Bluetooth and ANT+. The maker publishes the Bluetooth format.

!!! warning "Not a medical device."
    The temperature is an estimate. Do not use it to judge heat illness.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Put the sensor on.
2. Connect and subscribe to 00002101-5b1e-4347-b07c-97b514dae121.

Nothing to set up. Pairing a heart rate strap improves the estimate.

## Pairing

The maker's documents do not ask for a bond.

## Protocol Summary

Message on `00002101-…`, low byte first:

| Byte | Meaning |
|---|---|
| 0 | Flags: skin, reserved, quality, °F, heart rate, heat strain |
| 1–2 | Core temperature, 0.01 degrees |
| 3–4 | Skin temperature, 0.01 degrees |
| 5–6 | Reserved |
| 7 | Quality (low four bits) and heart rate state |
| 8 | Heart rate |
| 9 | Heat strain index, in tenths |

`7fff` means no reading. Flag bit 3 set means °F. The advertisement also carries the core
temperature in thousandths of a degree.

## How sure are we?

- **From the maker's documents:** everything.
- **Two slips in those documents:** the example for the advertisement gives two answers for the same bytes, and one example flag byte does not match its text. The layout is not affected.

See `device-specs/devices/core-body-temperature-sensor.yaml` for the full spec.
