# Molekule Air Purifiers

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Molekule
> **Manufacturer Status**: Active

## Overview

Air purifiers that take the Wi-Fi details over Bluetooth. The app controls them only through the maker's cloud, whose future is doubtful. The buttons on the purifier keep working.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (not tried by this project) |

Write the network name and password in one frame, then read the state.

1. Connect and read e302 and e303 for the networks.
2. Write the 100-byte frame to e308 in pieces of 20 bytes.
3. Wait for 0 or 1 on e304, which means connected.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `0dffe300-0171-44ad-a0de-a1dd61ece3d3` | `0dffe301-0171-44ad-a0de-a1dd61ece3d3` | Open network details, not used by the app |
| `0dffe300-0171-44ad-a0de-a1dd61ece3d3` | `0dffe302-0171-44ad-a0de-a1dd61ece3d3` | Number of networks |
| `0dffe300-0171-44ad-a0de-a1dd61ece3d3` | `0dffe303-0171-44ad-a0de-a1dd61ece3d3` | Network list |
| `0dffe300-0171-44ad-a0de-a1dd61ece3d3` | `0dffe304-0171-44ad-a0de-a1dd61ece3d3` | State |
| `0dffe300-0171-44ad-a0de-a1dd61ece3d3` | `0dffe308-0171-44ad-a0de-a1dd61ece3d3` | Network details |
| `fe4f` | | Molekule, advertised |
| `180a` | | Device information |

## How sure are we?

The UUIDs, the setup frame and the state values are clear in the app. No purifier was used.

Not known yet:

- What the security numbers mean.
- How later models are set up. The app's Bluetooth code treats every device as the first Molekule Air.

See `device-specs/devices/molekule-air.yaml` for the full spec.
