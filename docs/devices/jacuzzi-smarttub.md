# Jacuzzi SmartTub module

> **Status**: Spec Available (untested)
> **Protocol**: BLE (Wi-Fi setup)
> **Manufacturer**: Jacuzzi Group
> **Manufacturer Status**: Active

## Overview

A module inside a hot tub. Day-to-day control goes through the maker's cloud. The only local
interface found is a Bluetooth service for the Wi-Fi setup. This page is here so that a client
can name the device and explain what it can and cannot do.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The app stops with a message about a missing secret if the cloud gave it none. So a third party client probably cannot do the setup.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `6e400021-b5a3-f393-e0a9-e50e24dcca9e` | Wi-Fi setup | service |
| `6e400022-b5a3-f393-e0a9-e50e24dcca9e` | Transmit | write without response |
| `6e400023-b5a3-f393-e0a9-e50e24dcca9e` | Receive | notify |
| `6e400024-b5a3-f393-e0a9-e50e24dcca9e` | Version | read |

See `device-specs/devices/jacuzzi-smarttub.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service and its three characteristics
- **Well supported**: it is Particle's setup channel, encrypted with a secret from the account
- **Unknown**: Advertised name and services.
- **Unknown**: The secret.
- **Not tested**: none of this was run on a device by this project.

## References

- [python-smarttub](https://github.com/mdz/python-smarttub)
