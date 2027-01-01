# Motorline Gate Controllers

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Motorline
> **Manufacturer Status**: Active

## Overview

Gate and garage controllers with a phone app. They join home Wi-Fi, and Bluetooth is for that setup. Control goes through the cloud.

!!! warning "Safety"
    These devices move gates and doors. Do not send guessed messages to them.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | low (not tried by this project) |

The app gives the controller the home Wi-Fi details over Bluetooth. The messages were not read.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `63253a88-f379-4bcb-817c-f0640b9d792f` | | Setup (guess) |

## How sure are we?

Not at all sure. Only three UUIDs from the app. Their numbers, and a library in the app, fit the setup
protocol of Espressif chips.

Not known yet:

- What each UUID is.
- Any message.

See `device-specs/devices/motorline-gate.yaml` for the full spec.
