# Catlink litter boxes, feeders and fountains

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Catlink
> **Manufacturer Status**: Active

## Overview

Wi-Fi pet devices that run through the vendor's cloud. Bluetooth is only used to put them on Wi-Fi.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | low |

1. Add the device in the Catlink app.

Use the vendor app. The setup messages are in the spec, but the device still has to be added to a cloud account.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

| Name | Device |
|---|---|
| `Water_Net_Config1`, `Water_Net_Config2` | Pure Pro fountain |
| `CLK_WIRELESS_PURE` | Pure 3 fountain |
| `CLK_SCOOPER_C0700`, `CLK_SCOOPER_C08` | Litter box |
| `CLK_BAYMAX`, `CLK_GRAYMAX` | Litter box |
| `CLK_FEEDER_F02`, `F03`, `F04` | Feeder |
| `CLK_PRO_XS`, `CLK_C01_PRO_UL` | Litter box |
| `CLK_C07_VISUAL`, `CLK_C08_VISUAL`, `CLK_FEEDER5_VISUAL` | Litter box or feeder with a camera |
| `CLK_DRYER_D01`, `CLK_WH_01`, `AP_C01` | Dryer, heater, air purifier |

The setup service depends on the model.

| Service | Write | Notify | Models |
|---|---|---|---|
| `fee7` | `fec7` | `fec8` | 599, C07, C08, the fountains, feeders F03 and F04 |
| `a00a` | `b002` | `b003` | C08 Pro and Max, camera models, Pro Ultra, air purifier |
| `a002` | `c305` | `c304` | Pro XS, feeder F02 |
| `fff0` | `fff1` | `fff4` | Collars, and Pure Pro firmware. Not for Wi-Fi setup |

The older models take a binary message that starts with `fc` and ends with an XOR check. The newer
ones take JSON. The spec has both.

## How sure are we?

- **From the app:** the names, UUIDs and setup messages. None was tried.
- **Not known:** the answers in the binary form. Local control has not been found. Everything else goes through the cloud.

See `device-specs/devices/catlink-pet-devices.yaml` for the full spec.
