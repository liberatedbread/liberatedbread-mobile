# Bold Smart Cylinder

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Bold Security Technology
> **Manufacturer Status**: Active

## Overview

A battery door lock cylinder. A phone opens it over Bluetooth, but every session needs a key and a ready-made command from the vendor's cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | low |

1. Add the lock in the Bold app.
2. Get a handshake and an activate command for the lock from the Bold service.
3. Connect, subscribe to 6e400003 and do the handshake.
4. Send the activate command.

A Bold account is needed. The vendor's server issues the handshake and the commands.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

| Part | Value |
|---|---|
| Service | `0000fd30-…`, or Nordic UART on older locks |
| Write | `6e400002-…` |
| Notify | `6e400003-…` |
| Frame | type (1), length (2, low byte first), payload |

The lock is opened with AES-CTR messages. The key is in the handshake from the cloud.

| Advertisement byte | Meaning |
|---|---|
| 0, 1, 2 | Protocol version, type, model |
| 3–10 | Lock number, low byte first |
| 11 | Flags: installable, events waiting, needs time, firmware mode, woken up |

## How sure are we?

- **From the app:** UUIDs, frames, handshake and advertisement.
- **Not seen on the air** by us.
- **Not possible from this spec alone:** opening a lock. That needs data from the vendor's cloud.

See `device-specs/devices/bold-smart-lock.yaml` for the full spec.
