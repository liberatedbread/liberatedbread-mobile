# BlueSmart mia 2 Baby Bottle Sleeve

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: BlueSmart
> **Manufacturer Status**: Abandoned

## Overview

A sleeve for a baby bottle that weighs the milk and measures its temperature and angle.
The maker's website is gone and the app was withdrawn. The sleeve keeps a list of feeds
that a phone can read. The first mia is set up differently and is not covered.

The facts come from reading the Android app. This project has not tried them on a device.

Machine-readable spec: `device-specs/devices/bluesmart-mia-2.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, as far as the app shows |
| Method | `ble_direct` |
| Advertised name | `mia`, then a dash and the serial number |
| Passphrase protection | not_applicable (no network) |
| Confidence | low (app review only) |

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Not known |
| Bonding | Not known |

## Reading it

| Characteristic | Content |
|---|---|
| `ffa3` | Battery percent, and 1 while charging |
| `ffa4` | Scale factor, as text such as `0.13` |
| `ffd5` | The current feed: state, angle, temperature, start time |
| `ffd1` | How many feeds are stored |
| `ffd3` | Write an index here to ask for a stored feed |
| `ffd2` | The stored feed arrives here |

Temperature is the raw number × 0.02 − 273.15, in °C. Weight is the raw weight × the scale
factor.

!!! warning "Check the milk by hand"
    Nobody has compared these readings with a thermometer.

!!! warning "Do not write to `ffd4`"
    It holds the baby ID from the app. The app writes zeros there to remove the sleeve
    from an account, and what else that erases is not known.

## References

- Research note: `research-notes/bluesmart-mia.md`, with the app version and its hash
