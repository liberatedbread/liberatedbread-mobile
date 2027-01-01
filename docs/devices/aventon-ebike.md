# Aventon e-bikes

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Aventon
> **Manufacturer Status**: Active

## Overview

Electric bicycles with Bluetooth in the display. Only the services are known. This page cannot
read or control a bike yet.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Advertised name | Not known |
| Confidence | low (not tried by this project) |

Add the bike in the Aventon app.

## Pairing

Not known.

## Protocol Summary

| Direction | Service | Characteristic |
|---|---|---|
| From the bike | `0000ffe0-0000-1000-8000-00805f9b34fb` | `0000ffe4-0000-1000-8000-00805f9b34fb` |
| To the bike | `0000ffe5-0000-1000-8000-00805f9b34fb` | `0000ffe9-0000-1000-8000-00805f9b34fb` |

There are two kinds of frame. The newer one, with little-endian 16-bit numbers:

| Bytes | Meaning |
|---|---|
| 0-1 | `5a 5a` |
| 2-3 | CRC-16/MODBUS over everything from byte 4 |
| 4-5 | Command |
| 6-7 | Payload length |
| 8 on | Payload |

The app opens with commands 1 to 5, which carry 64-byte values. That looks like a signed handshake.
Older bikes use frames that start with `55`.

See `device-specs/devices/aventon-ebike.yaml` for the full spec.

## How sure are we?

The services are the defaults in the vendor's app, and the cloud can replace them for a given
bike. The newer frame is clear in the app's code. What the commands mean is open. The services are stock ones, so they do not prove that something is
an Aventon.

## References

- [Aventon app](https://www.aventon.com/pages/aventon-app)
