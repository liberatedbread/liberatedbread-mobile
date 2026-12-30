# RainPoint HCS048B Water Flow Meter

> **Status**: Spec Available (untested)
> **Protocol**: BLE (broadcast)
> **Manufacturer**: RainPoint
> **Manufacturer Status**: Active

## Overview

A battery meter that screws onto a garden tap. It broadcasts its totals about once a second,
so they can be read without the RainPoint app or an account. The layout comes from
[rp_flow_meter](https://github.com/agspoon/rp_flow_meter), an ESPHome reader.

It does not apply to RainPoint's 433 MHz sensors.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from an open-source reader, not tried) |

Fit three AAA alkaline batteries, and connect the meter in the marked flow direction.

## Pairing

None for reading.

## Protocol Summary

Service data under the 32-bit UUID `0x011b9191`, normally 24 bytes. Numbers are low byte
first, in steps of 0.1 L.

| From the end | Value |
|---|---|
| 15 | `9f`, then the last finished run |
| 10 | `cb`, then today's total |
| 5 | `b3`, then the lifetime total |

Count from the end, because the meter sometimes adds a byte before the first marker. Bit 5
of the fifth byte is set when the battery is low.

There is no flow rate. Work it out from the lifetime total over about 15 seconds.

The first four bytes are a fixed device ID, so leave them out of anything you share.

See `device-specs/devices/rainpoint-hcs048b.yaml` for the full spec.
