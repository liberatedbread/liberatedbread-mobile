# Microsoft Band and Band 2

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (vendor RFCOMM)
> **Manufacturer**: Microsoft
> **Manufacturer Status**: Unsupported

## Overview

A wristband with a touch screen and many sensors. Microsoft closed its services on 31 May 2019.
A Band that is already set up still works, and a client can read its version and sensors, set
the clock and send messages to it.

!!! danger "Do not factory reset a Band"
    First-time setup used the closed service. A Band that is reset may never work again.

Machine-readable spec: `device-specs/devices/microsoft-band.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, and only possible before 2019 |
| Method | `bt_classic_pairing` |
| Passphrase protection | not_applicable (no network) |
| Confidence | low |

These steps are for a Band that is already set up.

1. On the Band open **Settings**, then **Bluetooth**.
2. Pair from the computer or phone.
3. Open the command service and read the version.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Bonding | `required` |
| Unpairing | Not recorded |

## Protocol Summary

| Service | Use |
|---------|-----|
| `a502ca97-2ba5-413c-a4e0-13804e47b38f` | Commands |
| `c742e1a2-6320-5abc-9643-d206c677e580` | Sensor readings and events from the Band |

A request is its length, `F9 2E`, the command number, the data size and the arguments.
Numbers are little-endian. Data to write follows by itself. An answer ends with `FE A6` and a
4-byte status, where 0 is success.

| Command | Use |
|---------|-----|
| `7681` | Firmware versions and board number |
| `CA93` | Is setup finished? |
| `7501` | Set the time |
| `8F00`, `8F01` | Start or stop a sensor |
| `D402`, `D800`, `D403` | Change the colours |
| `CC00` | Show a message |
| `D492` | List the tiles |

The spec lists more, and names the commands to avoid.

## How sure are we?

**Well supported** (an open client and the app agree): the service numbers, framing,
command numbers and sensor values.

**Maybe:**

- The channel numbers 4 and 5 come from one client. Look them up instead.
- The pairing steps on the Band's screen.

**Not known:** the Bluetooth name, and whether a reset Band can be set up again.

## References

- [libmsftband](https://github.com/ksiazkowicz/libmsftband)
- [What you can still do with a Microsoft Band](https://support.microsoft.com/en-us/topic/what-can-i-still-do-with-my-microsoft-band-a2a59355-5be0-3441-9fff-4dc27bcbafb5)
