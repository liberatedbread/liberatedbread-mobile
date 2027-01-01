# Giant and Liv e-bikes (RideControl)

> **Status**: Spec Available (untested)
> **Protocol**: BLE (encrypted frames with fixed keys)
> **Manufacturer**: Giant

## Overview

Giant and Liv e-bikes carry a handlebar unit that talks Bluetooth to the
RideControl app. A client can read speed, power, cadence, torque, battery and
range, and press the unit's buttons. No account is needed. The same spec lists
the services of Giant's bike alarms and bike computers, which are not decoded.

## Initial Setup

Switch the bike on and connect. Subscribe to `4d500003-4745-5630-3031-e50e24dcca9e`, write
`connect`, then `enable_riding_data`.

The advertised name is binary and holds the frame number. Do not show it.

**Factory reset**: unknown.

## Protocol Summary

| UUID | Role |
|------|------|
| `4d500001-4745-5630-3031-e50e24dcca9e` | RideControl service |
| `4d500002-4745-5630-3031-e50e24dcca9e` | Commands |
| `4d500003-4745-5630-3031-e50e24dcca9e` | Replies and riding data |

An encrypted command is 20 bytes: `fb 21`, 16 bytes of AES-128-ECB, the key
number, and the XOR of everything before it. The plain text is the command
number, the data length, the data and zeros. There are 16 fixed keys, listed in
the spec. Replies start with `fc 21`.

`connect` in full: `fb 21 6a 42 4d 2c dc 39 d8 d0 46 68 06 b7 6f 92 5a 55 00 13`.

Live riding data starts with `fc 23` and is not encrypted:

| Offset | Value | Scale |
|--------|-------|-------|
| 2 | Speed, km/h | 0.1 |
| 4 | Torque, Nm | 0.1 |
| 6 | Cadence, rpm | 0.1 |
| 8 | Motor current, A | 0.01 (unsure) |
| 10 | Trip distance, km | 0.1 |
| 12 | Ride time | unit unknown |
| 14 | Power, W | 0.1 |
| 16 | Range, km | 1 |
| 17 | Battery, % | 1 |
| 18 | Error number | |

Two-byte values are little-endian. Changing the assist level and pressing the
power button are marked advanced, because someone may be riding.

## How sure are we?

- **Read in the app's code**: the services, the frame, the keys, the button
  presses, the battery pages and the riding data.
- **Maybe**: the motor current scale and the ride time. The app itself reads
  them wrongly, so it gives no proof.
- **Unknown**: whether the bike also wants a bond, the alarm's passkey and the
  bike computer messages.
- Nothing was tried on a bike. The sample frames are calculated.

## References

- [RideControl app](https://www.giant-bicycles.com/global/ridecontrol-app)
- [rpad300/KROMI_BIKECONTROL](https://github.com/rpad300/KROMI_BIKECONTROL)
- [hilli/giant-esp32](https://github.com/hilli/giant-esp32)
- [bobmorane83/Giant-CanBus](https://github.com/bobmorane83/Giant-CanBus)
- [RideControl app manual](https://static.giant-bicycles.com/Manuals/RideControlAppUserManual_2026V10_1776072011.pdf)
- [Giant e-bike manual](https://static.giant-bicycles.com/Manuals/E-Bike_manual_v80_EN_1622473866.pdf)
- [Smart Gateway manual](https://static.giant-bicycles.com/Manuals/E-bikeUsermanualSmartGateway20V11_en-EN_1774874236.pdf)

See `device-specs/devices/giant-ridecontrol.yaml` for the full spec.
