# dormakaba Bluetooth lock

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: dormakaba
> **Manufacturer Status**: Active

## Overview

This page helps to identify a dormakaba lock in a Bluetooth scan. Messages are encrypted with keys from a server, so control without the vendor app is not possible today.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE |
| Bluetooth name | `Doka` and the lock number in hex, or `dormakaba` with company number 29816 |
| Service | `6e400001-b5a3-f393-e0a9-e50e24dcca99` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

Keys come from a server.

1. Use the vendor app and its account.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

The app uses encryption with keys from the server.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Lock `6e400001-b5a3-f393-e0a9-e50e24dcca99` | `6e400002-b5a3-f393-e0a9-e50e24dcca99` | write | To the lock |
| Lock `6e400001-b5a3-f393-e0a9-e50e24dcca99` | `6e400003-b5a3-f393-e0a9-e50e24dcca99` | notify | From the lock |

| UUID | Name |
|---|---|
| `6e400002-b5a3-f393-e0a9-e50e24dcca99` | To the lock |
| `6e400003-b5a3-f393-e0a9-e50e24dcca99` | From the lock |

See `device-specs/devices/dormakaba-bluetooth-lock.yaml` for every field.

## How sure are we?

Well supported:

- The names, the company number, the UUIDs and their directions.

Maybes:

- Whether the lock puts the service UUID in its scan data. The app looks at names only.
- Which models this covers.

Still unknown:

- The message format and the keys.
- The model names.

## References

No public page about this protocol was found in the research.
