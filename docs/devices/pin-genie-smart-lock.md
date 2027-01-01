# PIN Genie smart locks

> **Status**: Identify only (untested)
> **Protocol**: BLE
> **Manufacturer**: PIN Genie
> **Manufacturer Status**: Active

## Overview

Keypad door locks with shuffled digits. The app joins a lock with the code from its card. The lock gives an id, and code and id together make the key for every later message. This spec explains the message form, the joining, the state answer, and how the open command is built. The open command is advanced and is not bound to an entity: it needs a deliberate action.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No network onboarding |
| Method | Set an owner code over Bluetooth with the activation code |
| Confidence | low |

**Factory reset**: Press the reset button under the battery cover, 1 or 3 seconds by model. You need the activation code to set the lock up again.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000fff0-0000-1000-8000-00805f9b34fb` | **Lock** | |
| `0000fff1-0000-1000-8000-00805f9b34fb` | To the lock | write |
| `0000fff4-0000-1000-8000-00805f9b34fb` | From the lock | read, notify |

Every message is `a1 b2 c3 d4`, a length, a body, one protection byte and a CRC-8. The body is joined by XOR with the key. The key is the owner code (one byte per digit) joined by XOR with the device id.

To read the state, send command `09` with the time. Bit 1 of byte 12 in the answer is set when the lock is open. To open, send `07`, key length, key, `02`, the access code, `00`, `01`. A last byte of `02` closes.

The full machine-readable spec is `device-specs/devices/pin-genie-smart-lock.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The message form and the check byte.
- The joining, the key, the state answer and the open message.

**Maybes**:

- Battery in percent.

**Not known**:

- Any Bluetooth name. The app lists everything with service `fff0`.
- How the guest key is made in detail.
- The keypad state bits.

## References

- [FCC PGD628F](https://fccid.co/fcc/2ASIVPGD628F)
- [FCC PGD688F](https://fccid.co/fcc/2ASIVPGD688F)
- [FCC PGD829AF](https://fccid.co/fcc/2ASIVPGD829AF)
