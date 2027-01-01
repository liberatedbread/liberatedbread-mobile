# Sennheiser MOMENTUM and ACCENTUM headphones

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (RFCOMM)
> **Manufacturer**: Sennheiser (Sonova)
> **Manufacturer Status**: Active

## Overview

Sennheiser headphones and earbuds for the Smart Control Plus app. This spec helps to recognise them and
points to the protocol they probably use. It has no commands.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Confidence | low (not tried by this project) |

Pair once in the phone's Bluetooth settings.

## Pairing

Ordinary Bluetooth pairing.

On MOMENTUM 4, ACCENTUM and ACCENTUM Plus hold the pairing button for 5 seconds.

## Resetting

Use the factory reset in the app. On ACCENTUM Plus, holding the multi-function button for 25 seconds does it too.

## Protocol Summary

The MOMENTUM 4 probably uses Qualcomm GAIA version 3 over RFCOMM with company number `0x0495`. Other
models may use an Airoha chip with another protocol. The numbers seen in the app are in the spec.

See `device-specs/devices/sennheiser-momentum.yaml` for the full spec.

## How sure are we?

Not very. The numbers are really in the app, but their roles are guesses. The GAIA part comes from open
projects that we did not check.

## References

- [omarchy-momentum4](https://github.com/DanSmith888/omarchy-momentum4)
- [momentum4-control for Linux](https://github.com/f3Y0/momentum4-control)
- [momentum4-control for Windows](https://github.com/Ariazonaa/momentum4-control)
