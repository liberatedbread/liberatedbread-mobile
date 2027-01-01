# Ledlenser Connect headlamps and lights

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Ledlenser
> **Manufacturer Status**: Active

## Overview

Headlamps, a camping lamp and work lights with an app. Everything runs over one Bluetooth service
without an account.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. No password is in the app's protocol. Whether the lamp asks for a bond is not known.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `cc000001-2018-2d22-0019-4d8983b8aaaa` | Lamp | service |
| `cc020001-2018-2d22-0019-4d8983b8aaaa` | To the lamp | write |
| `cc030001-2018-2d22-0019-4d8983b8aaaa` | From the lamp | notify |

### Messages

`aa 00`, operation, data length, data. Numbers are low byte first. Add `0x8000` to the operation
to write. Double every `aa` inside, and fill up to 20 bytes with zeros.

| Do | Send |
|----|------|
| Read the battery | `aa 00 64 00 00 00` and zeros |
| White at 50 %, MH11 | `aa 00 c8 80 05 00 01 00 32 00 00` and zeros |
| Off, MH11 | `aa 00 c8 80 05 00 00 00 00 00 00` and zeros |

See `device-specs/devices/ledlenser-connect.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, the frame, the operation codes and the light modes
- **Maybe**: bytes 3 and 4 of the light message: the app writes level then colour, but reads colour then level
- **Maybe**: which lamp takes the 5, 11 or 14 byte light message is inferred from the app
- **Maybe**: whether a lamp accepts a write without bonding
- **Unknown**: The profile layout.
- **Unknown**: What state the lamp puts in its advertisement.
- **Not tested**: none of this was run on a device by this project.

## References

- [MH11 quick guide](https://ledlenser.com/media/17/94/2b/1723170177/MH11_QUG_201801112.pdf)
- [ML6 Connect WL quick guide](https://ledlenser.com/media/cb/55/04/1724211982/ML6%20Connect%20WL%20QUG_V.01_20200615.pdf)
