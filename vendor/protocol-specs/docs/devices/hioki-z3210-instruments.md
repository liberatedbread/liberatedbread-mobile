# Hioki Instruments with the Z3210 Adapter

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Hioki
> **Manufacturer Status**: Active

## Overview

Hioki battery testers (BT3554-50 series), clamp meters (CM3286-50) and other instruments,
with the Z3210 wireless adapter fitted. Without the adapter these models have no Bluetooth.

Do not use a reading on a phone to decide that a circuit is safe to touch.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Fit the Z3210 behind the battery cover, switch the instrument on and connect. No reset was
found.

## Pairing

None, according to Hioki's guide.

## Protocol Summary

Commands and replies are text on one characteristic,
`78b028ce-affd-4967-ab9e-dc336c8c94e7`, in service `275ce3d8-b906-4475-8dd7-76af0db742bf`.
Turn on indications, then write a command ending in CR LF.

| Command | Answer |
|---|---|
| `*IDN?` | Maker, model, serial number, version |
| `:BLE:QMEAS?` | The present readings |
| `:BLE:FIRM:VER?` | The adapter's firmware version |

Each reading is in square brackets: value, prefix, unit, and codes that depend on the
instrument.

The adapter takes firmware updates through the standard Silicon Labs service. The spec
records this so that an app can recognise the service and leave it alone.

See `device-specs/devices/hioki-z3210-instruments.yaml` for the full spec.

## References

- [Hioki Wireless Adapter Z3210](https://www.hioki.com/global/products/specialized-solutions/connecting-instruments/id_6780)
