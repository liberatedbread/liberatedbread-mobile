# UNI-T Bluetooth Environmental Meters

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: UNI-T
> **Manufacturer Status**: Active

## Overview

| Model | Measures |
|---|---|
| UT333BT | Temperature and humidity |
| UT353BT | Sound level |
| UT363BT | Wind speed and temperature |
| UT383BT | Light |
| UT325F | Four thermocouples (layout only) |
| UT372D | Rotation speed (layout only) |
| UT381A | Light (layout only) |

The first four need the BT in the name. The same models without it have no Bluetooth.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Switch the meter's Bluetooth on and connect to the device named after the model. On the
UT325F and UT372D, hold MAX until the Bluetooth symbol flashes. On the UT381A, hold
MAX/MIN while it shows live readings. No account or PIN was found. Only the UT381A's
manual describes a reset, in its settings menu.

## Pairing

None found.

## Protocol Summary

Service `ff12`: subscribe to `ff02`, write to `ff01`. The four BT models send 19 bytes:

| Offset | Value |
|---|---|
| 0 | `aa bb 10 01` |
| 4 | What it is, such as `30` temperature or `34` humidity |
| 5 | The reading as six characters of text |
| 11 | Unit, in the last of four bytes |
| 15 | Mode, then status |
| 17 | Sum of all bytes before it, high byte first |

A button is `aa bb 04 30`, a code and the same kind of sum: Hold is
`aa bb 04 30 42 01 db`.

The UT381A may need a start command, `aa bb 03 39 01 a1`, before it sends readings. The
app always writes it.

See `device-specs/devices/uni-t-environmental-meters.yaml` for the full spec.
