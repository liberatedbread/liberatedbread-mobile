# Abode Lock

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Abode Systems
> **Manufacturer Status**: Active

## Overview

A door lock for the Abode alarm system. This page only helps to recognise it. No local lock or
unlock command was found.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Advertised name | Starts with `rev`, any case |
| Company number | `0x0B53`, then the serial number |
| Confidence | low (not tried by this project) |

Add the lock in the Abode app.

## Pairing

No Bluetooth bond was seen. The app and the lock agree on two secrets in messages.

## Protocol Summary

| Characteristic | Use |
|---|---|
| `0000ffe9-0000-1000-8000-00805f9b34fb` | Pairing, write |
| `0000ffe4-0000-1000-8000-00805f9b34fb` | Pairing, notify |
| `0000ffc1-0000-1000-8000-00805f9b34fb` | Wi-Fi, write |
| `0000ffc6-0000-1000-8000-00805f9b34fb` | Wi-Fi, notify |

A setup message is `01`, a step number, a checksum, a command and encrypted data. The cipher is
AES-128 and the first key is the lock's Bluetooth address. The spec lists the four steps. One of
them carries a key from the maker's cloud.

See `device-specs/devices/abode-lock.yaml` for the full spec.

## How sure are we?

The characteristics, the company number and the setup messages are in the vendor's app. Nothing
was tried on a lock. The name alone is a weak hint, so check the company number too.

## References

- [Abode Lock setup](https://help.goabode.com/en/articles/8914342-abode-lock-setup)
