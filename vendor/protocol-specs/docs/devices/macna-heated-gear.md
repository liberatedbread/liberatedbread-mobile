# Macna Heated Motorcycle Gear

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Macna
> **Manufacturer Status**: Active

## Overview

Heated jackets, vests, trousers, gloves, socks and grips. Each item is its own Bluetooth
device with four heat levels and a timer.

!!! warning "Heat against the body"
    Start low and choose the level with the wearer. Turn the heat off before disconnecting,
    and do not use it on anyone who cannot feel or react to heat.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Turn the gear on so that its Bluetooth light blinks, then connect to a name containing
`MACNA`.

## Pairing

None found.

## Protocol Summary

Service `0000ae00`. Write to `0000ae01`, listen on `0000ae02`. Every frame ends with the XOR
of the bytes before it.

| Frame, before the XOR | Meaning |
|---|---|
| `aa 55 01 02 03 <0–4>` | Level: off, 40, 60, 80, 100% |
| `aa 55 01 03 04 <hi> <lo>` | Off timer in seconds |
| `aa 55 01 02 02 01` | Ask for status |
| `aa 55 01 02 05 00` | Power off |
| `aa 55 01 02 06 00` | Power **on** |

[Savior Heat gear](savior-heat.md) shares the UUIDs, but there `06` means off. Check the name
before sending anything.

See `device-specs/devices/macna-heated-gear.yaml` for the full spec.
