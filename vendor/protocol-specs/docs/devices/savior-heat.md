# Savior Heat and Snow Deer Heated Gear

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Shenzhen Eigday Heating (Savior Heat, Snow Deer)
> **Manufacturer Status**: Active

## Overview

Heated gloves, socks, hats, clothing and footwear. A pair is two Bluetooth devices, so send
every command to both.

!!! warning "Heat against the body"
    Start low and choose the level with the wearer. Turn the heat off before disconnecting,
    and do not use it on anyone who cannot feel or react to heat.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

1. Slide the power switch on.
2. Hold the sync button for 1–2 seconds, until the Bluetooth light blinks.
3. Connect to a name containing `SAVIOR` or `SNOW DEER`.

## Pairing

No Bluetooth pairing was found; the sync button only makes the gear visible.

## Protocol Summary

Service `0000ae00`. Write to `0000ae01`, listen on `0000ae02`. Every frame ends with the XOR
of the bytes before it.

| Frame, before the XOR | Meaning |
|---|---|
| `aa 55 01 03 03 02 <0–3>` | Level: off, low, medium, high |
| `aa 55 01 03 04 01 <30–65>` | Hold a temperature, °C |
| `aa 55 01 03 05 <hi> <lo>` | Off timer in seconds, 0 cancels |
| `aa 55 01 02 06 00` | Power off |

There is no power-on command. [Macna gear](macna-heated-gear.md) shares the UUIDs but not the
command numbers.

See `device-specs/devices/savior-heat.yaml` for the full spec.
