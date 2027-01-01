# Perfect Bake, Drink and Blend scales

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Perfect Company
> **Manufacturer Status**: Shut down

## Overview

Kitchen scales that guided recipes in an app. The company is gone. The weight comes over Bluetooth with no account. Older models use the headphone jack instead and are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `1bc50001-0200-0aa5-e311-24cb004a98c5` | **Scale** | |
| `1bc50002-0200-0aa5-e311-24cb004a98c5` | Weight | read, notify |
| `1bc50006-0200-0aa5-e311-24cb004a98c5` | Tare | write |
| `1bc50007-0200-0aa5-e311-24cb004a98c5` | Weight state | read, notify |
| `18470001-b230-11e4-aea0-0002a5d5c51b` | **Blender** | |
| `0000180f-0000-1000-8000-00805f9b34fb` | **Battery** | |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery level | read, notify |

The full machine-readable spec is `device-specs/devices/perfect-company-scales.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The scale service, and which characteristic holds the weight, tare and state.
- A 32-bit weight divided by 1000.

**Maybes**:

- Grams as the unit.
- Which models have Bluetooth.

**Not known**:

- What the tare characteristic accepts. The app never writes to it: it subtracts the tare itself.
- The weight state values.
- The blender characteristics.

## References

- [FCC user manual](https://fccid.io/2AE3ABTM023PC/User-Manual/User-Manual-2787099.pdf)
- [BTS015PC manual](https://usermanual.wiki/Perfect/BTS015PC)
- [Perfect Bake 2.0 manual](https://www.manualslib.com/manual/1349633/Perfect-Company-Perfect-Bake-2-0.html)
