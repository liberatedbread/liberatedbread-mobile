# MOGA Controllers

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic RFCOMM/SPP
> **Manufacturer**: PowerA (BD&A)
> **Manufacturer Status**: Unsupported

## Overview

MOGA phone gamepads have a mode switch. **B mode** is a standard Bluetooth gamepad; use it when the controller has it. **A mode** is the private serial link the old MOGA app used, described here.

The machine-readable spec is `device-specs/devices/moga-controllers.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Models | MOGA, Pocket, Pro, Hero Power, Pro Power |
| Not covered | Rebel, Ace Power |
| A mode names | `MOGA`, `MOGA PRO`, `MOGA 2`, `MOGA PRO 2`, `BD&A` |
| B mode names | The same with `HID` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. Slide the switch to A or B. Blue lights flash for up to 180 seconds.
2. Pair in the system settings. The PIN is `1234` if asked.
3. In A mode, open SPP, set the player number (1 to 4), then ask for the state.

**Factory reset:** The manual has no factory reset. Pairing with a new device needs the old pairing removed first.

**Rebinding:** Remove the pairing on the old device before you pair with a new one.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `legacy_pin` |
| Bonding | required |
| PIN | `1234` |
| Confidence | medium |

## Protocol Summary

| Frame | Meaning |
|-------|---------|
| `5a 05 43 id xor` | Set the player number |
| `5a 05 41 id xor` | Ask for the state |
| `5a 05 44 id xor` | Tell me about changes |
| `5a 05 45 id xor`, `5a 05 46 id xor` | The same two, with analog triggers |
| `7a len 61/64/65/66 id ... xor` | State, 12 bytes, or 14 with triggers |

The last byte is the XOR of all bytes before it. A button bit is 1 when
pressed. Sticks are signed bytes with 0 in the centre and up positive.

Example: `5a 05 43 01 1d` sets player 1.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Packets, buttons and sticks. The maker's app and the open MogaSerial client agree.
- Mode switch and lights, from the Hero Power manual.

**Maybe**

- The low battery bit. The app reads it; MogaSerial's author found no battery report.
- That models other than the Pro Power act the same.

**Not known**

- Whether the low battery bit works.
- Player numbers above 5.
- The HID report layout in B mode.
- Serial behaviour of every model but the Pro Power.

## References

- [MogaSerial](https://github.com/Zel-os/MogaSerial)
- [MOGA Hero Power manual](https://fccid.io/YFK-00035301/User-Manual/User-Manual-2069854.pdf)
