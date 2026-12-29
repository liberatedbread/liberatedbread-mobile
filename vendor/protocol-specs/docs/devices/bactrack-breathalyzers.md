# BACtrack Bluetooth Breathalyzers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: BACtrack
> **Manufacturer Status**: Active

## Overview

C6, C8, Mobile and Vio breathalyzers that show the result on a phone.

**Never use a reading to decide whether to drive.** Alcohol keeps being absorbed after a test,
and 0.000 does not mean you are fit to drive. Not for medical, legal or workplace use.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's SDK, not tried) |

Connect from the app, turn on notifications, and start a test when the user asks. Show the countdown and tell them when to blow.

## Pairing

None found.

## Protocol Summary

| Model | Advertised service | Start a test | Result |
|---|---|---|---|
| C6, C8 | `d12efff0-…` | `00 01` to `862bfff1-…` | `80 06`, a byte, then × 0.001 % |
| Mobile (newer) | `3caa0001-…` | `02 72 03 e0` to `3caa0002-…` | `02 81 05`, then × 0.0001 % |

Results are high byte first. The older Mobile uses the same messages as the newer one on
different characteristics, and the Vio has its own. The spec has the countdown, blow and error
messages too.

See `device-specs/devices/bactrack-breathalyzers.yaml` for the full spec.
