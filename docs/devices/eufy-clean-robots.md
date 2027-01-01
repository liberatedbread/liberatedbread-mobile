# Eufy Clean robot vacuums

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Anker (eufy)
> **Manufacturer Status**: Active

## Overview

This page lists the Bluetooth services that eufy robots use for setup. Some of the setup messages are known, but all need the cloud. For control on the home network, look at the open programs below: they work with many older models.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and Wi-Fi |
| Bluetooth name | `eufy …` |
| Advertised service | `09fc95c0-c111-11e3-9904-0002a5d5c51b`, `253bffe9-8987-48a3-b1b5-d3c506fea2dd`, `8c850001-0302-41c5-b46e-cf057c562025` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | unknown |
| Confidence | low |

The spec has the messages of the X8 and the frame of the G50. All of them need a token from the
vendor's cloud.

1. Put the robot in Wi-Fi setup mode. Its manual says how.
2. Use the vendor app.

**Factory reset**: On the X8 Hybrid, hold the two Wi-Fi reset buttons for 5 seconds. Other models were
not checked.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

The robot belongs to an account.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Setup, most models `09fc95c0-c111-11e3-9904-0002a5d5c51b` | `16fe0d80-c111-11e3-b8c8-0002a5d5c51b` | write | To the robot |
| Setup, most models `09fc95c0-c111-11e3-9904-0002a5d5c51b` | `11fac9e0-c111-11e3-9246-0002a5d5c51b` | read | Read |
| Setup, most models `09fc95c0-c111-11e3-9904-0002a5d5c51b` | `1c927b50-c116-11e3-8a33-0800200c9a66` | notify | From the robot |
| Setup, X8 `253bffe9-8987-48a3-b1b5-d3c506fea2dd` | `491bb557-e129-4cf3-b8ae-bbc3c8752235` | read, write, notify | Setup |
| Setup, G50 `8c850001-0302-41c5-b46e-cf057c562025` | `8c850002-0302-41c5-b46e-cf057c562025` | write | To the robot |
| Setup, G50 `8c850001-0302-41c5-b46e-cf057c562025` | `8c850003-0302-41c5-b46e-cf057c562025` | read, notify | From the robot |

| UUID | Name |
|---|---|
| `16fe0d80-c111-11e3-b8c8-0002a5d5c51b` | To the robot |
| `11fac9e0-c111-11e3-9246-0002a5d5c51b` | Read |
| `1c927b50-c116-11e3-8a33-0800200c9a66` | From the robot |
| `491bb557-e129-4cf3-b8ae-bbc3c8752235` | Setup |
| `8c850002-0302-41c5-b46e-cf057c562025` | To the robot |
| `8c850003-0302-41c5-b46e-cf057c562025` | From the robot |

See `device-specs/devices/eufy-clean-robots.yaml` for every field.

## How sure are we?

Well supported:

- The UUIDs and their model groups.

Maybes:

- Which exact models are in each group.

Still unknown:

- The setup messages of most models.
- Which models use the newer cloud-only way.

## References

- [CodeFoodPixels/robovac](https://github.com/CodeFoodPixels/robovac)
- [apexad/eufy-robovac](https://github.com/apexad/eufy-robovac)
