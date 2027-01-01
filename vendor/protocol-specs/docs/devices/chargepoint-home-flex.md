# ChargePoint Home Flex charger

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: ChargePoint
> **Manufacturer Status**: Active

## Overview

A home car charger. Bluetooth is used once, to set the current limit and join Wi-Fi. After that the charger is run from the vendor's cloud.

!!! warning "A wrong current limit can start a fire."
    The limit must match the wiring and breaker. Only an electrician should set it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | low |

1. Have the charger installed. Then start setup in the ChargePoint app.
2. Connect and read the status characteristics.

An electrician wires the charger. The app then sets it up.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

Three status characteristics say how far setup has got: electrical, network and cloud.
Setup then writes the power source and the current limit in amps, and the Wi-Fi details.

| Characteristic | Use |
|---|---|
| `f24f7c35-…` | Current limit, one byte in amps |
| `e5debb4b-…` | Wi-Fi networks. Write `ff` to ask how many. Then write `fe` and read, once for each network. `fd` ends the list |
| `eb61f605-…`, `25a03f00-…` | Network name and passphrase |
| `3be83845-…` | Apply. Write `ff`, then read: 1 connected, 2 not connected, 3 connecting, 4 wrong password |

To find a charger, look in the manufacturer data of its advertisement. All 24 bytes start with
`00 24 b1 00 65 b8 49 03 a5 d8 fc 6b ad 9e 70 8f`. The last eight name the charger. This is not in the list of services.

## How sure are we?

- **From the app:** UUIDs and the values it writes.
- **Fuzzy:** the order of signal and security in a network reply.
- No way to start or stop charging over Bluetooth was found.

See `device-specs/devices/chargepoint-home-flex.yaml` for the full spec.
