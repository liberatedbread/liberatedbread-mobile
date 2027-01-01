# Roca In-Wash Shower Toilet

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Roca
> **Manufacturer Status**: Active

## Overview

A toilet with a washing nozzle and a warm air dryer. It can be controlled over Bluetooth
without the cloud, after a login.

The login needs a 16-byte constant from the vendor's app. We describe the login but do not print
the constant. The [open-source client](https://github.com/IsaacVI/roca-inwash-ha) has it.

!!! warning "Water and heat on a person"
    Start a wash or the dryer only for the person sitting on the toilet. Use the lowest settings
    first and keep Stop within reach.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, but a login |
| Method | `ble_direct` |
| Confidence | low (not tried here) |

1. Connect and turn on notifications on `fabae004` and `fabae006`.
2. Send `00 03` and read the toilet's address from the answer.
3. Build the key from the constant and the address, and answer the challenge.

## Pairing

No Bluetooth pairing. The login is part of the protocol and is repeated on every connection.

## Protocol Summary

Service `fabaee02-4910-473c-be46-960948c2f59c`. Write to `fabae002`. Numbers have the high byte
first. There is no checksum.

| Frame | Meaning |
|---|---|
| `03 01 <node> <register> <count>` | Read registers |
| `03 02 <node> <register> <count> <values>` | Write registers |
| `04 00 0a 04 00` and eight zeros | Start rear wash |
| `04 00 0a 05 00` and eight zeros | Start front wash |
| `04 00 0a 06 00` and eight zeros | Start dryer |
| `04 00 0a 00 03` and eight zeros | Stop |

Writing registers is described but not offered as a command.

## How sure are we?

- **One client, one toilet:** its author uses it on firmware 3.29. The model is not stated, so
  other Roca models may differ.
- **Maybe:** the two temperature registers in °F. Only the README mentions them.
- **Not known:** the status register, and the four bytes before each answer.

See `device-specs/devices/roca-inwash-toilet.yaml` for the full spec.
