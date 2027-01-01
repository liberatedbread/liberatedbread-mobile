# Leviton Decora Smart Wi-Fi dimmers, switches and plugs

> **Status**: Spec Available (untested)
> **Protocol**: HomeKit over Wi-Fi
> **Manufacturer**: Leviton
> **Manufacturer Status**: Active

## Overview

Wall dimmers, switches and plugs with Wi-Fi. The vendor app goes through the cloud. Many models also
have HomeKit, which works on the home network without the cloud.

Pair the device with a HomeKit controller, such as the HomeKit Device integration of Home Assistant.
The YAML file lists the maker's own HomeKit numbers, so that the extra settings can be named: lowest and
highest level, fade times, load type, motion sensor and status light.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | low |

**Factory reset** (not tried here):

1. Hold the top of the rocker for 14 seconds. The light turns amber after 7 seconds. Keep holding.
2. Let go when the light flashes red and amber fast.

Clears Wi-Fi and settings.

## Pairing

Pairing required: Yes. Security mode: `unknown`. HomeKit asks for the 8-digit code of the device. One home at a time can hold the pairing.

## Protocol Summary

See `device-specs/devices/leviton-decora-smart-wifi.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the HomeKit numbers
- **Well supported**: which models offer HomeKit, as far as the instruction sheets say so
- **Well supported**: the reset steps
- **Maybe**: the values that each number takes
- **Maybe**: which product has the Bluetooth services: the app only holds an example called LEVCI-Modb
- **Unknown**: Value ranges.
- **Unknown**: The Bluetooth messages for Wi-Fi setup.
- **Not tested**: none of this was run on a device by this project.

## References

- [D26HD instruction sheet](https://leviton.com/content/dam/leviton/residential/product_documents/instruction_sheet/DI-000-D26HD-02A-W.pdf)
