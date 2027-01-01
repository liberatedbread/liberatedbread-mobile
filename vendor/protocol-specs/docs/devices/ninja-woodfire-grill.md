# Ninja Woodfire ProConnect grills

> **Status**: Identify only (untested)
> **Protocol**: BLE
> **Manufacturer**: SharkNinja
> **Manufacturer Status**: Active

## Overview

Outdoor electric grills and smokers with an app. They can be read and controlled over Bluetooth without the cloud, but the messages are encrypted. The owner must take the keys from a copy of the vendor app once. This spec describes the messages and holds no keys.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect with your own keys |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

No Bluetooth bond. Messages use AES keys that depend on the grill address. The cited project has a tool that reads them from your own copy of the app.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000fcbb-0000-1000-8000-00805f9b34fb` | **Grill** | |
| `0000b001-0000-1000-8000-00805f9b34fb` | Session start | read |
| `0000b002-0000-1000-8000-00805f9b34fb` | To the grill | write |
| `0000b003-0000-1000-8000-00805f9b34fb` | Extra messages | notify |
| `0000b004-0000-1000-8000-00805f9b34fb` | From the grill | indicate |

The full machine-readable spec is `device-specs/devices/ninja-woodfire-grill.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The message form and the advertised state on the OG900-EU.
- The cook command (`0a`) and its byte layout (mode, smoke, temperature, time,
  probes), documented as advanced and not bound to an entity because a remote
  start can cause a fire.
- To stop, send `0a 00 01` and 20 zero bytes. There is no off mode.

**Maybes**:

- Other models and regions.
- Times longer than about four hours.

**Not known**:

- The other fields of the state message.
- Messages of other Ninja products.

## References

- [ninja-woodfire-integration](https://github.com/coxtor/ninja-woodfire-integration)
- [Connect to the app](https://support.ninjakitchen.com/hc/en-us/articles/10634413428252-How-to-Connect-to-the-App-Ninja-Woodfire-Pro-Connect-XL-Outdoor-Grill-Smoker)
