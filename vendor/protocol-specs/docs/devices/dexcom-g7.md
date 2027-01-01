# Dexcom G7

> **Status**: Identify-only (untested)
> **Protocol**: BLE (authenticated and encrypted)
> **Manufacturer**: Dexcom
> **Manufacturer Status**: Active

## Overview

A glucose sensor worn on the body. This page helps to recognise it and names the parts of its protocol. It cannot read glucose.

It also holds the little that is known of Abbott's FreeStyle Libre 2 and 3.

!!! warning "Never use this spec to decide on insulin, food or treatment"
    A wrong or missing glucose value can kill. Use the maker's app or receiver. A second client may also take the connection away from the app and stop its alarms. Do not connect to a sensor that someone relies on.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Service | Probably `febc`, which the Bluetooth SIG gives to Dexcom |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

1. Put on the sensor and pair it in the Dexcom app, as the guide says.

**Factory reset**: The sensor is used once and thrown away.

## Pairing

The vendor's app uses a password-based key exchange, certificates and then a Bluetooth bond. This project does not describe a way round them.

## Protocol Summary

The service has a control characteristic, two for authentication and one for stored readings. Their UUIDs were not recovered. The control message numbers are in the spec. No byte layout is given, because none was recovered.

See `device-specs/devices/dexcom-g7.yaml` for every field.

## How sure are we?

Low. The advertised service is a hypothesis. A UUID list from a text search of the app does not hold Bluetooth UUIDs, and it is not used here.

Still unknown:

- Advertised name and data.
- GATT UUIDs.
- The layout, unit and scale of a glucose reading.
- Everything about the FreeStyle Libre radio protocol.

## References

- [Dexcom G7 User Guide](https://dexcompdf.s3.us-west-2.amazonaws.com/en-us/G7-CGM-Users-Guide.pdf)
- [Dexcom G7 15 Day User Guide](https://dexcompdf.s3.us-west-2.amazonaws.com/en-us/G7-15-CGM-Users-Guide.pdf)
