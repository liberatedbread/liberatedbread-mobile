# Swimmo Swimming Watch

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Low Energy
> **Manufacturer**: Swimmo
> **Manufacturer Status**: Unsupported

## Overview

A swimming watch that counts laps and measures pulse. Its app is no longer in the store. Over
Bluetooth a client can set the clock and pool, load workouts and read finished swims.

The watch first wants a password string. The app sends the account number, or one space when
signed out. Nobody has checked which strings a watch accepts.

Machine-readable spec: `device-specs/devices/swimmo-watch.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No network to join. Connect as below |
| Method | `ble_direct` |
| Passphrase protection | not_applicable (no network) |
| Confidence | low (app code) |

1. Wake the watch near the phone or computer.
2. Connect, write the password string, and read it back. A first byte of 2 means accepted.
3. Set the clock.

!!! warning "Factory reset"
    Writing `AA` to the reset characteristic deletes the swims and settings.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Unknown |
| Bonding | Unknown |
| Unpairing | Not recorded |

## Protocol Summary

All the vendor's numbers have the form `4d16xxxx-37b9-e213-60de-c20a3692e96f`.

| Characteristic | Use |
|----------------|-----|
| `5001` | Date, time and time zone |
| `5002` | Everyday watch face on or off |
| `5003` | Pool length: unit (1 yards, 2 metres), then the length |
| `5004` | Swimmer: gender, age, weight |
| `5005` | Vibration alerts |
| `5101` | Ten workout slots of 3 bytes |
| `5102` | Swims: write `01` and a number, then read until it ends |
| `5201` | Password string |
| `5403` | Factory reset |
| `0001` in service `0000` | Firmware update |

A swim is 21 bytes, then 9 bytes for each lap. Numbers are little-endian.

## How sure are we?

**Well supported** (read from the app's code): the services, the clock, swimmer, alert and
workout layouts, the swim record, and the firmware page checksum.

**Maybe:**

- Bytes 12 and 13 of a swim are the lap count, but the app also stores them as distance.
- Which password strings work.
- The manufacturer data in the advertisement.

## References

- [Swimmo full user manual](https://www.swimmo.com/guides/swimmo-full-user-manual.pdf)
