# eQ-3 eqiva Bluetooth Smart Lock

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: eQ-3
> **Manufacturer Status**: Active

## Overview

A motor lock for European door cylinders. It talks Bluetooth only, with no account.

A client can add itself as a user with the QR code on the key card. After that it can lock, unlock, open and read the state.

!!! warning "This can unlock a door"
    Unlock and open commands let people in. Test with the door open and a normal key in your pocket.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE |
| Advertised name | `KEY-BLE`, exactly |
| Service | `58e06900-15d8-11e6-b737-0002a5d5c51b` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

Without the key card, or a user key you already made, there is no way in.

1. Find the key card and read its QR code. It holds the address, the 16-byte card key and the serial number. The format is in protocol_details.key_card.
2. Press and hold the Unlock button until the yellow light flashes. Expect: The lock accepts a new user.
3. Send the pairing request with a random 16-byte user key, encrypted with the card key. Expect: An answer with security. Keep the user number and the user key.

**Factory reset**: Take off the battery cover and take out one battery. Hold the Lock button for 4 seconds while you put it back, until the light flashes orange quickly. Let go, then hold Lock for 4 more seconds until the light is green. All settings are deleted. The lock turns to the open position once, so keep the door open.

**New phone or network**: Each phone or computer adds its own user with the key card.

## Pairing

No Bluetooth bonding. The lock and the client share a 16-byte user key, and every secure message carries a counter and a 4-byte check value.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Lock `58e06900-15d8-11e6-b737-0002a5d5c51b` | `3141dd40-15db-11e6-a24b-0002a5d5c51b` | write | To the lock |
| Lock `58e06900-15d8-11e6-b737-0002a5d5c51b` | `359d4820-15db-11e6-82bd-0002a5d5c51b` | notify | From the lock |

See `device-specs/devices/eqiva-bluetooth-smart-lock.yaml` for every field.

## How sure are we?

Well supported:

- Message numbers, fragments, encryption and the lock states. They come from an open client that works with real locks.
- Adding a user with the key card.
- The name in a scan. The vendor app looks for it.
- The reset, from the vendor's manual.

Maybes:

- If the lock advertises its service UUID.

Still unknown:

- Status bytes 4 and 5, and several flags.
- How to remove one user.

## References

- [oyooyo/keyble](https://github.com/oyooyo/keyble)
