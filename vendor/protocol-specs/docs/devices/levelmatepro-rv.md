# LevelMatePRO RV levelling sensor

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: LogicBlue Technology
> **Manufacturer Status**: Active

## Overview

A small battery sensor fixed to a trailer or motorhome. It reports how far each side and the
front must be raised, plus the raw tilt angles, temperature and battery.

The lift values are whole numbers. The vendor app multiplies them by 0.25 to get inches, so one
step is a quarter of an inch. A side lift above 0 means that the passenger side is low. A front
lift below 0 means that the front is too high.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. Before it writes settings the app writes a 4-byte password to `aa21`. Whether plain reads need it is not known.

The password comes from the Bluetooth name and the time of day, not from an account. The name is `LMPR0` and hex digits. Call the first two digits after `LMPR0` P and the next two Q, as hex numbers. The bytes are P + minute + 82, minute, Q + hour + 55, hour. The hour is 0 to 11, and each byte is taken modulo 256. At 3:20 the name `LMPR01A2B` gives `80 14 65 03`.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000aa10-0000-1000-8000-00805f9b34fb` | Level | service |
| `0000aa11-0000-1000-8000-00805f9b34fb` | Pitch | read, notify |
| `0000aa12-0000-1000-8000-00805f9b34fb` | Roll | read, notify |
| `0000aa13-0000-1000-8000-00805f9b34fb` | Side lift | read, notify |
| `0000aa14-0000-1000-8000-00805f9b34fb` | Front lift | read, notify |
| `0000aa1f-0000-1000-8000-00805f9b34fb` | Hitch difference | read, notify |
| `0000aa20-0000-1000-8000-00805f9b34fb` | Temperature | read |
| `0000aa19-0000-1000-8000-00805f9b34fb` | Set level | write |
| `0000180f-0000-1000-8000-00805f9b34fb` | Battery Service | service |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery Level | read |

See `device-specs/devices/levelmatepro-rv.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, the characteristics and their number types, the signs and the password
- **Maybe**: lift values count quarter inches: the app multiplies by 0.25 for its inch display
- **Maybe**: pitch and roll are probably degrees
- **Maybe**: whether values are pushed or must be read
- **Unknown**: Whether plain reads need the password.
- **Unknown**: Whether the first generation has all of these.
- **Not tested**: none of this was run on a device by this project.

## References

- [LevelMatePRO user manual](https://cdn.shopify.com/s/files/1/0641/8402/5309/files/LVM_PRO_User_Manual_04092025.pdf?v=1744827671)
