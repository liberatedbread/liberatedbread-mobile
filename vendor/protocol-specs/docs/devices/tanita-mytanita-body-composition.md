# Tanita Body Composition Monitors (My TANITA)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Tanita
> **Manufacturer Status**: Active

## Overview

Bathroom scales (BC-401, RD-953, RD-545, RD-901, BC-333) that measure weight, body fat,
muscle and water. A client can start a measurement and collect stored results.

The spec does not cover saving a profile, because that replaces the one in the slot. Create it
on the scale or in Tanita's app.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

On a BC-401, start with the scale off and hold SET for 3 seconds. If the phone cannot connect
again later, remove the scale from its Bluetooth settings and pair again.

## Pairing

Required. No PIN was found.

## Protocol Summary

The scale is named `TNT_PAIR`. Write to `273e5107` and listen on `273e510e`, both in service
`273e5100-6b90-4779-83b8-b8bf1dadac35`.

A message is a length, a type, a payload and a checksum, high byte first. It is cut into pieces of
16 bytes with a four-byte header each. A result is a list of tags and values:

| Tag | Value |
|---|---|
| `6021` | Weight, hundredths |
| `6022` | Body fat, tenths of a percent |
| `6023` | Muscle mass, hundredths |
| `602b` | Body water, tenths of a percent |
| `6027` | Basal metabolic rate, kcal |

All `f` means no reading.

See `device-specs/devices/tanita-mytanita-body-composition.yaml` for the full spec.
