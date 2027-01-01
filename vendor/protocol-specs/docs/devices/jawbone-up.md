# Jawbone UP2, UP3, UP4 and UP Move

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Jawbone (Aliph)
> **Manufacturer Status**: Shutdown

## Overview

Step and sleep bands from a company that closed in 2017. The app is dead, but the band never needed
a server to pair: the phone makes a key and the wearer confirms it. A new client can do the same.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

**Factory reset**: A reset command exists over Bluetooth. Steps on the band were not found.

## Pairing

Pairing required: Yes. Security mode: `app_layer`. A band drops the link when the key is wrong.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `151c0000-4580-4111-9ca1-5056f3454fbc` | Control | service |
| `151c0001-4580-4111-9ca1-5056f3454fbc` | Clock | write |
| `151c0002-4580-4111-9ca1-5056f3454fbc` | Link control | read, write |
| `151c1000-4580-4111-9ca1-5056f3454fbc` | Messages | service |
| `151c1001-4580-4111-9ca1-5056f3454fbc` | To the band | write |
| `151c1002-4580-4111-9ca1-5056f3454fbc` | From the band | indicate |
| `151c2000-4580-4111-9ca1-5056f3454fbc` | Second stream | service |
| `151c3000-4580-4111-9ca1-5056f3454fbc` | Firmware | service |

### Login in short

1. Ask for the version (type 0).
2. First time only: send a random key (type 3) and confirm on the band.
3. Prove the key both ways (types 4 and 5).
4. Exchange two seeds (type 6). Everything after that is encrypted.

Then `40` buzzes, and the band reports its battery with `84`.

See `device-specs/devices/jawbone-up.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: service, packets, login and the buzz command (the app and an open test that worked on a UP2 in 2015 agree)
- **Maybe**: which of the bands answer: the test was on a UP2; the app treats all Bluetooth bands alike
- **Maybe**: the resting heart rate answer is from the app only
- **Maybe**: how a band is put in pairing mode differs by model and was not recorded
- **Unknown**: How to confirm pairing on each model.
- **Unknown**: The stored record layout.
- **Not tested**: none of this was run on a device by this project.

## References

- [UP2 Reverse Engineering](https://stefano.brilli.me/blog/up2_reverse_engineering/)
