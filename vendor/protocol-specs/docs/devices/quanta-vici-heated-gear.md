# Quanta Vici Smart Heated Gloves

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Quanta Vici
> **Manufacturer Status**: Active

## Overview

Heated gloves that can hold a temperature or run at a fixed level. Each glove is its own
Bluetooth device.

!!! warning "Heat against the body"
    Start low and choose the level with the wearer. Turn the heat off before disconnecting,
    and do not use it on anyone who cannot feel or react to heat.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Switch the glove on and connect to the device with `QV` in its name. Check for the service
below, because the name alone is a weak match.

## Pairing

None found.

## Protocol Summary

Service `ecab0420-dd54-40e5-936c-844f12305247`. Characteristics share its ending. Numbers are low byte first.

| Starts | Use |
|---|---|
| `ecab0421` | Target, one byte, 20–55 °C |
| `ecab0422` | Level: 0 off, 1 low, 2 medium, 3 high |
| `ecab0423` | Battery, volts × 100 |
| `ecab0425` | Heater on or off |
| `ecab0426` | Temperature, signed, °C × 100 |
| `ecab042c` | 1 temperature mode, 2 level mode |

In temperature mode the app turns the heat "off" by setting 20 °C. In a colder place the
heater may still run, so check `ecab0425` afterwards.

See `device-specs/devices/quanta-vici-heated-gear.yaml` for the full spec.
