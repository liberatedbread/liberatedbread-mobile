# Level Bolt, Level Touch and Level Lock+

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Level Home
> **Manufacturer Status**: Active

## Overview

A lock that hides in the door. This page names its Bluetooth service so that a client can recognise
it. The messages are encrypted with keys from the Level account.

The advertisement carries service data under `fdbf`: firmware version, whether the lock is owned,
whether it is paired with HomeKit, a product number, and the encrypted lock state.

For local control, pair the lock with a HomeKit controller. Remove it from Apple Home first if it is
there.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The vendor app needs an account and its own keys. HomeKit needs the setup code.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000fdbf-0000-1000-8000-00805f9b34fb` | Level | service |
| `00000010-0000-1000-8000-00805f9b34fb` | Commands | write |
| `00000011-0000-1000-8000-00805f9b34fb` | Status | read, notify |
| `00000012-0000-1000-8000-00805f9b34fb` | Responses | notify |
| `00000013-0000-1000-8000-00805f9b34fb` | Firmware update control | write |
| `00000014-0000-1000-8000-00805f9b34fb` | Firmware update data | write |
| `00000018-0000-1000-8000-00805f9b34fb` | Status 2 | read, notify |

See `device-specs/devices/level-lock.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service number fdbf
- **Well supported**: the lock works with Apple Home
- **Well supported**: the role of each characteristic, and that the service data is advertised
- **Maybe**: how each characteristic is read or written
- **Unknown**: Advertised name.
- **Unknown**: The encryption and framing of the vendor service.
- **Not tested**: none of this was run on a device by this project.
