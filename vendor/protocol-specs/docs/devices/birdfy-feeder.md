# Birdfy bird feeder cameras

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Netvue
> **Manufacturer Status**: Active

## Overview

Bird feeders, baths and nest boxes with a camera. Bluetooth puts them on Wi-Fi. Video goes through
the cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Account | Needed for the binding key and for video |
| Wi-Fi password | Sent over Bluetooth with no encryption |
| Confidence | medium (not tried by this project) |

Put the camera in setup mode and connect to the device whose name starts with `Netvue_`. Log in,
ask for the networks and send the chosen one.

## Pairing

None was found.

## Protocol Summary

There are two forms.

| Form | Service | To the camera | From the camera |
|---|---|---|---|
| A | `0000fff0-0000-1000-8000-00805f9b34fb` | `0000fff2-0000-1000-8000-00805f9b34fb` | `0000fff1-0000-1000-8000-00805f9b34fb` |
| B | `0000fff1-0000-1000-8000-00805f9b34fb` | `0000fff3-0000-1000-8000-00805f9b34fb` | `0000fff2-0000-1000-8000-00805f9b34fb` |

Both carry text such as `req:sta_scan/v1`, a newline and JSON. The frames around the text differ
and both have checksums. Every packet must be confirmed, in both directions. Form B always uses
packets of 20 bytes. The spec shows an example of each.

See `device-specs/devices/birdfy-feeder.yaml` for the full spec.

## How sure are we?

The messages and both frames come from the maker's app. We made the examples ourselves with its
rules, so they are not recorded traffic. We do not know which model uses which form.

## References

- [homeassistant-birdfy](https://github.com/dakahler/homeassistant-birdfy)
- [birdfy-bridge](https://github.com/jezewjme/birdfy-bridge)
