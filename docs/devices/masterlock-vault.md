# Master Lock Bluetooth Locks

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Master Lock
> **Manufacturer Status**: Active

## Overview

Padlocks and lock boxes of the Master Lock Vault range. They can be recognised, but each session needs a key from the maker's server.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

## Pairing

Sessions are encrypted with keys from the maker's server.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `94e00001-5d5b-11e4-846f-4437e6b36dfb` | `94e00002-5d5b-11e4-846f-4437e6b36dfb` | Messages |

A lock that waits for a firmware update offers `94e00000-5d5b-11e4-846f-4437e6b36dfb` instead.

## How sure are we?

The UUIDs and advert layout come from the app. Opening a lock without the maker's keys is not possible from what is known.

Not known yet:

- Whether keys keep working when the account is gone.

See `device-specs/devices/masterlock-vault.yaml` for the full spec.
