# Circular Ring

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Circular SAS
> **Manufacturer Status**: Active

## Overview

A ring that measures heart rate, sleep and oxygen. The phone reads it over Bluetooth, and the scores are worked out in the vendor's cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | low |

1. Pair the ring in the Circular app.

Use the vendor app. Most messages are not known.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

The two generations use different services.

| UUID | Use |
|---|---|
| `6e400001-b5a3-…` | Main link of the first ring |
| `6e400002-…` | App to ring |
| `6e400003-…` | Ring to app |
| `1822` | Main link of Ring 2 |
| `66fe` | Ring 2, both ways |
| `fe59` | Firmware update, first ring |
| `fef5` | Firmware update, Ring 2 |

The first ring takes short text commands. `BAT` asks for the battery and `FWV` for the firmware version. Do not send `FBD`. It deletes the stored data.

## How sure are we?

- **In the app:** the UUIDs, the text commands, and the names, which start with `Circular_` or `Circular2_`.
- **Not known:** how the ring answers, and every message of Ring 2.

See `device-specs/devices/circular-ring.yaml` for the full spec.
