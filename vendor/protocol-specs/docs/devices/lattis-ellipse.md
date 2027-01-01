# Lattis Ellipse bike lock

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Lattis (formerly Velo Labs)
> **Manufacturer Status**: Unsupported

## Overview

A smart U-lock for bikes. The maker no longer looks after it. Everything runs over Bluetooth, but
the lock only listens to a phone that holds a key and a message the maker's server once signed.
If you still have the app working, save its data.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium |

**Factory reset**: Only a Bluetooth reset command is known. A reset lock would need the maker's server again, so do not send it.

## Pairing

Pairing required: Yes. Security mode: `app_layer`. The login below. No Bluetooth bond was seen in the app.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `d3995e00-fa57-11e4-ae59-0002a5d5c51b` | Login | service |
| `d3995e01-fa57-11e4-ae59-0002a5d5c51b` | Signed message | write |
| `d3995e02-fa57-11e4-ae59-0002a5d5c51b` | Public key | write |
| `d3995e03-fa57-11e4-ae59-0002a5d5c51b` | Challenge key | write |
| `d3995e04-fa57-11e4-ae59-0002a5d5c51b` | Challenge | read, write |
| `d3995e05-fa57-11e4-ae59-0002a5d5c51b` | Login state | read, notify |
| `d3995e40-fa57-11e4-ae59-0002a5d5c51b` | Hardware | service |
| `d3995e41-fa57-11e4-ae59-0002a5d5c51b` | LED | write |
| `d3995e42-fa57-11e4-ae59-0002a5d5c51b` | Lock | write |
| `d3995e43-fa57-11e4-ae59-0002a5d5c51b` | State | read, notify |
| `d3995e44-fa57-11e4-ae59-0002a5d5c51b` | Magnetometer | read, notify |
| `d3995e45-fa57-11e4-ae59-0002a5d5c51b` | Radio power | write |
| `d3995e46-fa57-11e4-ae59-0002a5d5c51b` | Motion | read, notify |
| `d3995e80-fa57-11e4-ae59-0002a5d5c51b` | Settings | service |
| `d3995e81-fa57-11e4-ae59-0002a5d5c51b` | Reset | write |
| `d3995e82-fa57-11e4-ae59-0002a5d5c51b` | Bolt adjustment | write |
| `d3995e83-fa57-11e4-ae59-0002a5d5c51b` | Serial number | read |
| `d3995e84-fa57-11e4-ae59-0002a5d5c51b` | Touchpad code | write |
| `d3995d01-fa57-11e4-ae59-0002a5d5c51b` | Firmware version | read |
| `d3995d02-fa57-11e4-ae59-0002a5d5c51b` | Firmware data | write |
| `d3995d03-fa57-11e4-ae59-0002a5d5c51b` | Firmware status | read, notify |
| `d3995d04-fa57-11e4-ae59-0002a5d5c51b` | Firmware finished | write |

### Login

1. Read the login state (`e05`). Only a lock without an owner (`05 00 00` or `06 00 00`) gets the
   public key (`e02`) and then the challenge key (`e03`).
2. Write the signed message (`e01`).
3. Read the challenge (`e04`), hash it with the challenge key, write the result back.
4. Then `00` on `e42` opens and `01` closes.

See `device-specs/devices/lattis-ellipse.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the services, the login steps and the lock bytes
- **Maybe**: a new phone probably cannot be added without the maker's server
- **Unknown**: What starts the login of older locks.
- **Unknown**: Whether a signed message expires.
- **Not tested**: none of this was run on a device by this project.
