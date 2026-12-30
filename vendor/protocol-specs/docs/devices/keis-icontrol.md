# Keis iControl Heat Controller

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Keis Apparel
> **Manufacturer Status**: Active

## Overview

The optional Bluetooth power controller for Keis heated motorcycle clothing. Three heat levels
and off. Do not make a rider look at a phone to change the level.

**This heats clothing worn against the body and can burn skin.** Start low, keep Off within one tap,
and do not use it on anyone who cannot feel or react to heat.

What the heater does when the connection is lost is not known, so send Off before disconnecting.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | Contains `KEIS-CCAF` |
| Confidence | medium (from the vendor's app, not tried) |

Connect the controller to the clothing and its power, then connect to it.

## Pairing

The first time, write `a0` and press the button on the controller within 30 seconds. It answers
`a1`. There is no Bluetooth pairing and no key.

## Protocol Summary

Service `00035b03-58e6-07dd-021a-08123a000300`, a stock serial service that other products also
have, so match on the name. Everything uses `…0301`, one byte at a time.

| Send | Meaning |
|---|---|
| `30` | Off |
| `32`, `34`, `36` | Low, medium, high |
| `37` | Ask for the level. The answer is `37` and the level; `ff` is also off |

The controller sends the level by itself when it changes, and `f1` when it wants the app to
disconnect.

See `device-specs/devices/keis-icontrol.yaml` for the full spec.

## References

- [Keis Bluetooth power controller](https://keisapparel.com/products/heated-clothing-optional-bluetooth-power-controller)
