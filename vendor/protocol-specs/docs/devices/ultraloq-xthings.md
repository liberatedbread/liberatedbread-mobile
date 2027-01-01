# ULTRALOQ smart locks

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Xthings (U-tec)
> **Manufacturer Status**: Active

## Overview

Door locks with an encrypted Bluetooth LE protocol. An open client can read and turn them once you have the user number and password from the vendor's account.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium (not tried here) |

The vendor's app and an account are needed once. Fetch the user number and password from there.

## Pairing

There is no Bluetooth bond. The app encrypts each message.

## Protocol Summary

Messages go through `7201` in service `7200`. Work out the key from whichever of `7220`, `7223` or
`7221` the lock has. Before encryption a message is:

`7f | length (2, low byte first) | command | data | CRC-8`

`43` asks for the battery, `50` for the state, `55` unlocks, `56` locks. An answer has `80` added
to the command.

## How sure are we?

- **Good:** Keys, messages and answers. An open client uses them.
- **Maybe:** Newer Matter models may not have this service.
- **Maybe:** It is not clear which commands need the login first.
- **Not known:** Whether the Matter models still use this service.
- **Not known:** The advertised name.
- **Not known:** Which commands need the login first. The open client is not consistent.

See `device-specs/devices/ultraloq-xthings.yaml` for the full spec.
