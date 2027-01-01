# Melitta Barista T and TS Smart Coffee Machines

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Melitta
> **Manufacturer Status**: Active

## Overview

Bean-to-cup coffee machines with Bluetooth. A client can read what the machine is doing and start a drink. Nivona machines use the same message family with other keys.

!!! warning "Safety"
    Starting a drink runs a hot brewer with nobody at the machine. Put a cup under the spout first and keep children away. The machine can also be told to steam-clean or descale.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

1. Accept the pairing request and compare the number on both screens.
2. Connect, turn on notifications on ad02 and send the HU handshake.
3. Send HX every 1 to 5 seconds to follow the machine.

## Pairing

The machine bonds over Bluetooth, then wants the HU handshake on every connection.

Open the Bluetooth or app connection menu on the machine.

## Protocol Summary

Text-like frames: `S`, two letters, encrypted data, `E`. The key is the same for all machines; a handshake adds a prefix per connection.

| Letters | Use |
|---|---|
| `HU` | Handshake |
| `HX` | Status: process, step, what it needs, progress |
| `HC` / `HJ` | Read or write a recipe |
| `HE` | Start |
| `HZ` | Stop |
| `HR` / `HW` | Read or write a setting |

To brew: read a recipe, write it to slot 400, write its name to 401, then start. Starting alone is accepted but does nothing.

| Service | Characteristic | Use |
|---|---|---|
| `0000ad00-b35c-11e4-9813-0002a5d5c51b` | `0000ad03-b35c-11e4-9813-0002a5d5c51b` | Requests |
| `0000ad00-b35c-11e4-9813-0002a5d5c51b` | `0000ad02-b35c-11e4-9813-0002a5d5c51b` | Replies |

## How sure are we?

Good. It comes from an open client used on real machines. The frame, the handshake and its check were also worked out again on a public log of the vendor app with a real machine, and they match.

Not known yet:

- Whether other Melitta models answer.
- Nivona keys, which differ per model.

See `device-specs/devices/melitta-barista-smart.yaml` for the full spec.
