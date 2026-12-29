# ThermaCELL ProFLEX Heated Insoles and Heat Pack

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Schawbel Technologies (ThermaCELL)
> **Manufacturer Status**: The Android app is no longer on Google Play

## Overview

Rechargeable heated insoles and a pocket warmer. Each insole is its own Bluetooth device.
The manual says they keep heating when the app or phone is switched off, and that only
removing the batteries turns them off completely.

!!! warning "Heat against the body"
    Start low and choose the level with the wearer. Turn the heat off before disconnecting,
    and do not use it on anyone who cannot feel or react to heat.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Insert the charged batteries, connect, and accept the phone's pairing request.
The PIN is `0000` unless the owner has set another.

## Pairing

The phone may ask to pair. Separately, the client writes a four-digit PIN to the unit before
it can read or set the heat. Writing other digits to a unit still on `0000` sets a new PIN.

## Protocol Summary

ProFLEX uses service `779b70ab-9ec4-458f-a7b6-c93f0d5fb3a2` and the Heat Pack `ed0833ee-eef2-4e02-b8c4-2506583973d7`.

| Characteristic starts | Use |
|---|---|
| `00000020` | PIN, four ASCII digits |
| `00000030` | Heat: 0 off, 5 low, 8 medium, 12 high |
| `000000b0` | Bit 1 is set while charging |
| `00000060` | Factory reset |

Battery is the standard Battery Service. The broadcast also carries the heat level.

See `device-specs/devices/thermacell-heated-insoles.yaml` for the full spec.
