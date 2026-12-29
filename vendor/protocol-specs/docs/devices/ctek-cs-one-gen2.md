# CTEK CS ONE Battery Charger (Gen 2)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: CTEK
> **Manufacturer Status**: Active

## Overview

A 12 V car battery charger. A client can read the battery voltage, current, charge level,
time left and more. No command is known, so it cannot start or stop a charge.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from an open-source gateway, not tried) |

Close the CTEK app first: the charger takes one connection at a time. If pairing fails,
unplug the charger, plug it in and try again.

## Pairing

Required, with the six-digit PIN that appears when you first pair the charger with the CTEK app.

## Protocol Summary

The service is `f00a0001-d91a-4679-9261-542c9bc01626`. Each value has its own
characteristic and is read, high byte first.

| Characteristic | Value |
|---|---|
| `f00a0002` | Battery voltage, mV |
| `f00a0004` | Output current, mA |
| `f00a0007` | Charger temperature, hundredths of °C, signed |
| `f00a0027` | Charge level: the second byte, % |
| `f00a0028` | Time left, hours |

What the charger advertises is not known.

See `device-specs/devices/ctek-cs-one-gen2.yaml` for the full spec.
