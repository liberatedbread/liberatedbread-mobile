# Lockly smart locks

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Lockly
> **Manufacturer Status**: Active

## Overview

Door locks with a keypad on a touch screen. The Bluetooth frame is known, but what is inside is
encrypted with a key that belongs to the owner. This page helps to recognise the traffic.

The service is `fff0`, which is very common. Do not treat a device as a Lockly lock because of it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset** (not tried here):

1. If the lock was never connected to the app, press the reset button for 3 seconds.
2. If it was, use Perform Factory Reset in the app settings.

Deletes all stored data. You need the activation code to connect again. Other models may differ.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The app knows a master code for each lock and encrypts with it. The code comes from the first setup and the account.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000fff0-0000-1000-8000-00805f9b34fb` | Messages | service |
| `0000fff1-0000-1000-8000-00805f9b34fb` | To the lock | write |
| `0000fff4-0000-1000-8000-00805f9b34fb` | From the lock | notify |

See `device-specs/devices/lockly-smart-lock.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, the frame and the checksum
- **Maybe**: the advertised name of most models
- **Well supported**: the order of the status bytes after decryption
- **Unknown**: How the key is made.
- **Unknown**: Advertising data.
- **Not tested**: none of this was run on a device by this project.

## References

- [Lockly Fortis manual](https://fccid.co/api/files/s2/fccids/2ASIVPGD738/files/f2089dc9_13_PGD738_Users_Manual.pdf)
- [Lockly Vision manual](https://fccid.co/api/files/s2/fccids/2ASIVPGT798/files/636e57cb_UserManual.pdf)
