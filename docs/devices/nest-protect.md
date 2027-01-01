# Nest Protect (2nd generation)

> **Status**: Identify-only (untested)
> **Protocol**: BLE (advertisement only)
> **Manufacturer**: Nest Labs (Google)
> **Manufacturer Status**: Active

## Overview

A smoke and carbon monoxide alarm. A Bluetooth scan can find the alarms and tell them apart.
It cannot tell whether one is sounding, or its battery level.

!!! warning "Life safety"
    Never rely on this for a warning, and never connect to an alarm.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, in the vendor's app |
| Method | `cloud_account` |
| Confidence | low (no local way is known) |

1. Set the alarm up in the vendor's app. A scan needs nothing more.

## Pairing

Encrypted, and only for the vendor's app.

## Protocol Summary

The alarm advertises `0000feaf` with 17 bytes of data. The low byte comes first.

| Byte | Meaning |
|---|---|
| 0–3 | `10 01 00 02` |
| 4–5 | Vendor, `5a 23` |
| 6–7 | Product, `09 00` for this model |
| 8–15 | The alarm's own number |
| 16 | Pairing status |

Other Nest products use the same service, so check the product.

## How sure are we?

- **Seen by us:** the advertisement, from five alarms.
- **Not known:** the first generation, and whether anything changes
  while an alarm sounds.

See `device-specs/devices/nest-protect.yaml` for the full spec.
