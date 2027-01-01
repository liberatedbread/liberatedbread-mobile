# Anker Nebula Projectors

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Anker
> **Manufacturer Status**: Active

## Overview

Small projectors with a phone remote app. The app lists the models and their Bluetooth packet sizes. The messages are hidden by app protection.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

The facts we have are under `protocol_details` in the spec.

## How sure are we?

Only the model list is sure. That the names are advertised is a guess.

Not known yet:

- Service UUIDs and messages.
- Whether power-on works from standby.

See `device-specs/devices/nebula-projectors.yaml` for the full spec.
