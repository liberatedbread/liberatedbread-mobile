# SofaBaton U1, U2 and U3 remotes

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: SofaBaton
> **Manufacturer Status**: Active

## Overview

Universal remotes without a hub. The app fills them over Bluetooth. A client can read the battery and the
firmware version and change the screen settings.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and use it. No account is needed for the Bluetooth link.

## Pairing

Not known. The app has no step of its own for it.

## Protocol Summary

Service `fff0`: write to `fff2`, answers on `fff1`. The frames are like those of the
[SofaBaton hubs](sofabaton-x-hub.md).

| Frame | Use |
|---|---|
| `a5 5a 00 01 00` | U1, U2: information. Battery percent in byte 10 |
| `a5 5a 00 a4 a3` | U1, U2: read the screen time |
| `a5 5a 00 a0 9f` | U1, U2: read the brightness |
| `a5 5a 01 a2 <3 or 10> <sum>` | U1, U2: set the brightness |
| `a5 5a 01 a6 <seconds> <sum>` | U1, U2: set the screen time, 5, 10 or 30 |
| `a5 5a 00 1d 1c` | U1, U2: erase the remote. **Advanced.** |
| `a5 5a 01 01 ff f3` | U3: information |
| `a5 5a 00 0a 24` | U3: list devices |

On a U3 the last byte is a CRC-8 (polynomial 07), not a sum.

See `device-specs/devices/sofabaton-u-remotes.yaml` for the full spec.

## How sure are we?

The frames and the information layout are clear in the vendor's app. A U3 has a name that starts with
`SOFA_U3`. For a U1 or U2 only the letters SB and service `fff0` are known. Both are common, so check
the answer before you trust a match.

## References

- [SofaBaton U2 manual](https://www.sofabaton.com/wp-content/uploads/2024/03/U2-Instruction-manual-2023125.pdf)
