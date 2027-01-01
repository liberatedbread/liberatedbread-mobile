# Cardo Packtalk and Freecom intercoms

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Cardo Systems
> **Manufacturer Status**: Active

## Overview

Motorcycle helmet intercoms. The app talks to them over Bluetooth Classic, and to newer ones over Bluetooth LE too.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Pair the intercom in the phone's Bluetooth settings.
2. Connect and subscribe to cd007f82-8b0b-11e6-ae22-56b6b6499611.

Pair it to the phone first.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

| UUID | Use |
|---|---|
| `cd007f80-…` | Service |
| `cd007f81-…` | Write |
| `cd007f82-…` | Notify |

A message is one operation byte and then its data. Bluetooth Classic uses serial channel 12.

| Operation | Use |
|---|---|
| `00` / `10` / `40` | Get, set or report a setting |
| `02`, `03`, `04` | Serial number, version, name |
| `22` | Choose which status messages to get |
| `30` | Do an action: two-byte number, count of extra bytes, extra bytes |
| `50` | State |
| `51` | Battery: low 7 bits are percent, top bit is charging |
| `60`–`69` | Group riding |

## How sure are we?

- **From the app:** the UUIDs, the operation numbers and the action messages.
- **Fuzzy:** how to recognise one in a scan. The app uses devices already paired with the phone and never
  scans.
- Older models use another protocol on service `fd01`.

See `device-specs/devices/cardo-intercom.yaml` for the full spec.
