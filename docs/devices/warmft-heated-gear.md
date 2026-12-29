# WARMFT Heated Gear

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Shenzhen Luona Technology
> **Manufacturer Status**: Active

## Overview

Heated socks, clothing, hats, scarves, gloves and waist warmers. A pair is two Bluetooth
devices. The towel warmer and heated cushion in the same app use other frames and are not
covered.

!!! warning "Heat against the body"
    Start low and choose the level with the wearer. Turn the heat off before disconnecting,
    and do not use it on anyone who cannot feel or react to heat.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Switch the gear on and connect. Names look like `vm-00-xxxx`.

## Pairing

None found.

## Protocol Summary

Service `00007200`. Write to `00007202`, listen on `00007201`. There is no checksum.

| Frame | Meaning |
|---|---|
| `55 01 00 aa` | Ask for status |
| `55 01 05 00 <°C> 01 <min> 00 00 aa` | Heat, on `vm`, `vl` and `vn` |
| `55 01 05 00 32 00 00 00 00 aa` | Off |

`vy` products have two zones and a longer frame. Keep to 50–65 °C unless you know the model:
that is the range every single-zone model accepts. On `vm` products the vendor's app shows
5 °C less than it sends.

Set a duration. 0 has no limit.

See `device-specs/devices/warmft-heated-gear.yaml` for the full spec.
