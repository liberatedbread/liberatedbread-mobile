# Thermrup Smart Heat Duo Insoles

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Zewox (Thermrup)
> **Manufacturer Status**: Active

## Overview

App-controlled heated insoles. Each insole is its own Bluetooth device, and the client keeps
the two in step.

!!! warning "Heat against the body"
    Start low and choose the level with the wearer. Turn the heat off before disconnecting,
    and do not use it on anyone who cannot feel or react to heat.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Switch both insoles on, put them in pairing mode, and connect. How to start pairing mode is
not in the app; check the insole's leaflet.

## Pairing

No Bluetooth pairing was found. The app adds an insole only while its manufacturer data ends
in `ff ff`.

## Protocol Summary

Service `0000ae00`. Write to `0000ae01`, listen on `0000ae04`. There is no checksum.

| Frame | Meaning |
|---|---|
| `ab 27 00 c9` | Off |
| `ab 27 01 c9` | On |
| `ab 24 <40–65> c9` | Temperature, °C |
| `ab 10 00 c9` | Ask for status |

The status has the temperature at byte 5, power at 6 and a battery step from 0 to 4 at 8.

See `device-specs/devices/thermrup-smart-heat.yaml` for the full spec.
