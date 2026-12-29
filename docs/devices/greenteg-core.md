# greenTEG CORE Body Temperature Sensor

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: greenTEG AG
> **Manufacturer Status**: Active

## Overview

A chest sensor that estimates core body temperature about once a second. It also sends ANT+.

The value is an estimate for training. It is not a medical reading or a heat-illness alarm.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's documents, not tried) |

Wear it so that it wakes up. Then either listen to its broadcast, or connect and subscribe.

## Pairing

None needed.

## Protocol Summary

Match the advertised service `00002100-5b1e-4347-b07c-97b514dae121`, not the name.

The broadcast has the core temperature in manufacturer data `0x0BF6`: the last two bytes, low
byte first, in steps of 0.001 °C.

`2101` sends ten bytes, low byte first:

| Offset | Value |
|---|---|
| 0 | Flags. Bit 3 means temperatures are in °F |
| 1 | Core temperature, × 0.01. `0x7FFF` is no reading |
| 3 | Skin temperature, × 0.01 |
| 7 | Reading quality, and whether a heart-rate strap is being received |
| 8 | Heart rate, 0 for none |
| 9 | Heat strain index, × 0.1 |

A client can also send the sensor a heart rate through `2102`.

See `device-specs/devices/greenteg-core.yaml` for the full spec.
