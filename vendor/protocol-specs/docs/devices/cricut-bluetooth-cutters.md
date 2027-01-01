# Cricut cutters and heat presses (Bluetooth)

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Cricut
> **Manufacturer Status**: Active

## Overview

Cricut cutting machines and heat presses with Bluetooth. This covers how to recognise them. What they say is encrypted and not decoded.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | low |

1. Turn the machine on.
2. Pair it in Design Space.

Use the vendor app. The session is encrypted.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

| UUID | Use |
|---|---|
| `cb0f0001-04ee-…` | Advertised by cutting machines |
| `00001000-a448-…` | Advertised by heat presses |
| `49535343-fe7d-…` | Serial link on some machines |
| `49535343-1e4d-…`, `49535343-8841-…` | Its two directions |

The newest app can also talk to some machines over the network.

## How sure are we?

- **From the app:** UUIDs and company number.
- **Not decoded:** the handshake and the cutting commands.
- The older USB machines have their own spec, `cricut-legacy-usb`.

See `device-specs/devices/cricut-bluetooth-cutters.yaml` for the full spec.
