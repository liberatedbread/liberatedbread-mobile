# Cowboy electric bike

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Cowboy
> **Manufacturer Status**: Active

## Overview

A connected electric bike. After pairing with the bike's six-digit code, a client can unlock it and switch the lights.

!!! warning "Do not change the motor settings."
    Some public guides raise the speed limit. That is illegal on the road in many countries. This spec leaves those messages out.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Find the bike's six-digit code.
2. Connect and pair with that code.
3. Write to c0b0a001 to unlock, or to 6e400002 for the lights.

You need the six-digit code of your bike.

## Pairing

Six digits, from the owner's account.

## Protocol Summary

`c0b0a001-…` takes one byte to lock or unlock. `6e400002-…` takes Modbus messages for device
`0a`, with the usual Modbus checksum.

| Message | Use |
|---|---|
| `0a 10 00 01 00 01 02 00 01 15 71` | Lights on |
| `0a 10 00 01 00 01 02 00 00 d4 b1` | Lights off |
| `0a 10 00 14 00 01 02 00 01 17 b4` | Automatic unlock on |
| `0a 03 00 2a 00 01 a4 b9` | Read the battery charge |
| `01 03 01 04 00 01 c4 37` | Read the speed from the motor controller, `01` |

Answers come on `6e400003-…`. The spec lists more registers.

## How sure are we?

- **From open projects:** the messages. The checksums are right; we worked them out again.
- **From the app:** the UUIDs, the message format and the register lists.
- Newer bikes may differ. The projects are mostly about the first three generations; one also worked on a
  Cowboy 4.

See `device-specs/devices/cowboy-ebike.yaml` for the full spec.
