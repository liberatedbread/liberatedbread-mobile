# The MeatStick Wireless Thermometers

> **Status**: Reads temperatures from the advertisement (untested)
> **Protocol**: BLE
> **Manufacturer**: The MeatStick
> **Manufacturer Status**: Active

## Overview

Wireless meat probes with a charging base. Probes send their
temperatures in the Bluetooth advertisement, so no connection is needed.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Scan, and read the service data.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | `6e400002-…`, `6e400003-…` | Settings, updates, stored history |
| `00060000-f8ce-11e4-abf4-0002a5d5c51b` | | Firmware update |

A probe is named with one letter and six hex digits. Its readings are in the
service data of `af0b` or `ae0b`. The letter tells which of three layouts to
use. On the newest layout each value is 10 bits, and
`temperature = raw x 0.2 - 20` in C. The base sends its own air temperature and
fan state.

## How sure are we?

Fairly sure of the layouts. They come from the app's own decoder. Nobody here
has checked them on a probe.

Not known yet:

- Which shop name goes with which letter.
- Where each sensor sits in the probe.

See `device-specs/devices/meatstick-thermometer.yaml` for the full spec.
