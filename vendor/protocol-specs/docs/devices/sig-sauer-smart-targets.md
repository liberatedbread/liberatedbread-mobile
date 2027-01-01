# SIG Sauer T200 and T300 smart targets

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: SIG Sauer
> **Manufacturer Status**: Active

## Overview

Practice targets that report each hit over Bluetooth. The T200 is a steel target, and the T300 holds
paper. The lights can be set.

Never rely on an app to tell you that a range is clear.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Look for a name that contains `SIG` (T200) or `TST` (T300). Connect and listen. No account is needed for the Bluetooth link.

## Pairing

None.

## Protocol Summary

| Target | Service | Characteristic |
|---|---|---|
| T200 | `49531753-fe44-4a66-8fa9-9fafd278e452` | `fff2`, notifications |
| T300 | `ffe0` | `ffe1`, notifications and writes |

Both send JSON. Key `d` is the kind: `b` heartbeat with battery `P`, `i` hit with `x` and `y`, `s` zone
status. Writes are `01 00`, length, JSON text, CRC, `04`.

Keep-alive: `01 00 07 7B 22 64 22 3A 31 7D 20 00 04`

See `device-specs/devices/sig-sauer-smart-targets.yaml` for the full spec.

## How sure are we?

The services, the frame and the messages are clear in the vendor's app. The app finds targets by their
name. What else a target advertises and the unit of the hit position are not known.

## References

- No public links.
