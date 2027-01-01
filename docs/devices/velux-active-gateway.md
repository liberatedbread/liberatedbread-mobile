# VELUX ACTIVE gateway

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi (HomeKit)
> **Manufacturer**: VELUX (made by Netatmo)
> **Manufacturer Status**: Active

## Overview

A gateway for VELUX windows, blinds and shutters. Use HomeKit for local control.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium (not tried here) |

Set it up with the vendor's app or the Apple Home app.

## Pairing

HomeKit pairing with the code of the gateway.

## Protocol Summary

A new gateway opens the network `Velux Gateway-` and six hex digits for set-up. After that it
announces `_netcom._tcp` and `_hap._tcp`. Control runs over standard HomeKit. The
open clients for this gateway all use the cloud.

## How sure are we?

- **Good:** HomeKit support. The maker states it.
- **Maybe:** `_netcom._tcp` is shared with Netatmo products, so it does not prove the model.
- **Maybe:** HomeKit without internet was not checked.
- **Not known:** Whether newer firmware still announces both names.
- **Not known:** Which windows and sensors appear in HomeKit.
- **Not known:** Factory reset.

See `device-specs/devices/velux-active-gateway.yaml` for the full spec.
