# BMW Motorrad ConnectedRide cradle and heated jacket

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: BMW Motorrad
> **Manufacturer Status**: Active

## Overview

Accessories for BMW motorcycles. The ConnectedRide Cradle holds a phone and passes on the handlebar wheel. The heated jacket is set from the phone.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | low |

1. Pair the accessory in the Connected Ride app.

Use the vendor app.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

| Device | Service | Characteristics |
|---|---|---|
| Cradle | `0000cade-…34fb` | `cd0e` live data, `cd1e` info, `cd2e` update, `cd3e` extended info, `cdae` login, `cdce` commands |
| Cradle electronics | `00002bde-…0242ac130003` | `2d0e` live data, `2d1e` info, `2d2e` update, `2d3e` extended commands, `2dae` login, `2dce` commands |
| Heated jacket | `0000ecfe-…34fc` | `ec0e` info, `ec1e` update, `ec2e` login, `ec3e` settings, `ec4e` log |

The motorcycle's own display uses separate UUIDs over Bluetooth Classic.

## How sure are we?

- **From the app:** the UUIDs.
- **From the app:** the roles of each characteristic, the login maths for the jacket, and the jacket's 20-byte settings (heat, venting, pump, lights).
- **Guess:** scanning by these service UUIDs. The app matches an accessory by its service list once connected.
- **Not known:** the handlebar-wheel data layout, and the login constants for the cradle.

See `device-specs/devices/bmw-motorrad-connectedride.yaml` for the full spec.
