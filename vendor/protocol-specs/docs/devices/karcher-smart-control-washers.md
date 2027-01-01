# Kärcher K 5 and K 7 Smart Control pressure washers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Alfred Kärcher SE & Co. KG
> **Manufacturer Status**: Active

## Overview

Pressure washers with a Bluetooth link to the phone. A client can read the pressure level, the
battery, the run time at each level and the temperature, and can set the level.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The app knows the states bonding and functional. We did not find out if the phone must bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `2189c000-5702-4c4c-bf89-1a8f843ae25e` | Messages (hardware version 3) | service |
| `d04dc001-d0f9-4e7e-b0f0-8720189f753f` | To the washer | write |
| `3c2dc002-1487-460d-aec9-14401a430a6a` | From the washer | notify |
| `4e130500-c9b6-42c1-9a78-10a3c26fa07d` | Bluetooth module update (hardware version 3) | service |
| `0000fefb-0000-1000-8000-00805f9b34fb` | Messages (hardware versions 1 and 2) | service |
| `00000001-0000-1000-8000-008025000000` | To the washer | write without response |
| `00000002-0000-1000-8000-008025000000` | From the washer | notify |
| `00000003-0000-1000-8000-008025000000` | Credits to the washer | write |
| `00000004-0000-1000-8000-008025000000` | Credits from the washer | indicate |

### One message

`fe 00 06 00 71 13` asks for the battery. The last two bytes are a CRC-16 (start `ffff`,
polynomial `1021`) with the low byte first. The answer starts with `fe 01 06 01`.

See `device-specs/devices/karcher-smart-control-washers.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: both sets of services
- **Well supported**: the message layout, the message numbers and the checksum
- **Maybe**: the battery is that of the spray gun
- **Maybe**: levels 8 to 10 are probably for another lance or for detergent
- **Maybe**: whether the washer must be paired first
- **Unknown**: Advertised services.
- **Unknown**: Bonding.
- **Unknown**: Unit of message 5.
- **Not tested**: none of this was run on a device by this project.
