# Petnet SmartFeeder (second generation)

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Petnet
> **Manufacturer Status**: Shut down

## Overview

A pet feeder from a company that is gone. Bluetooth puts it on Wi-Fi. Feeding went through the vendor cloud, which is off. Nothing here feeds a pet. It may help someone who wants to point the feeder at their own server.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Wi-Fi over Bluetooth |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `5fb90001-1178-45f0-a8cb-fd25b4f8d9dc` | **Feeder setup** | |
| `5fb90002-1178-45f0-a8cb-fd25b4f8d9dc` | Wi-Fi details | write |
| `5fb90003-1178-45f0-a8cb-fd25b4f8d9dc` | Setup state | read, notify |
| `5fb90004-1178-45f0-a8cb-fd25b4f8d9dc` | Device ID | read |

The state is plain text, such as `STATUS_WIFI_FOUND`, `STATUS_WIFI_IP`,
`ERROR_WIFI_CONN` (often a wrong password) or `ERROR_PN_CONN` (the vendor server
did not answer, which is expected now). Write the Wi-Fi record in parts of at
most 20 bytes.

The full machine-readable spec is `device-specs/devices/petnet-smartfeeder-v2.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The UUIDs, the record layout and the state texts.

**Maybes**:

- The name pattern, `SF` and the MAC address.

**Not known**:

- Whether the feeder keeps the Wi-Fi details when the server does not answer.
- How the feeder talks to its server, and how to feed locally.

## References

- Our own reading of the vendor app. No public source is known.
