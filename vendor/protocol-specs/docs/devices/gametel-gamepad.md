# Gametel Bluetooth Gamepad

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic RFCOMM/SPP
> **Manufacturer**: Fructel AB
> **Manufacturer Status**: Abandoned

## Overview

A clip-on phone gamepad from 2012 with four modes. **Android mode** has its own serial protocol, described here. **iOS mode** types [iCade](icade-controllers.md) letters. The other two modes are a standard Bluetooth gamepad and keyboard, and need no special client.

The machine-readable spec is `device-specs/devices/gametel-gamepad.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Controls | D-pad, four action buttons, two shoulder buttons, Start, Select. No sticks. |
| Private service | `6ae94aad-1f69-4499-9791-e5bc1dbfbbd3` |
| FCC ID | ANRGAMETELB |
| Power | USB charging |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. With the gamepad off, hold START and an action button for 3 seconds until the green light blinks. Top is Android, left is iOS, right is HID Gamepad, bottom is HID Keyboard.
2. Let go, then hold START for 3 seconds.
3. Pair in the system settings. The PIN is `0000` if asked.
4. In Android mode, find the private service by SDP and open it.

**Factory reset:** With the gamepad off, hold START and SELECT for 3 seconds. This removes the pairing of the selected mode.

**Rebinding:** Firmware 1.5 remembers one host for each mode.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `legacy_pin` |
| Bonding | required |
| PIN | `0000` |
| Confidence | medium |

## Protocol Summary

A frame is `02`, the payload, `03`. Inside the payload, `02`, `03` and `1b` are
sent as `1b` and the byte XOR `20`. There is no checksum.

| Payload | Meaning |
|---------|---------|
| `03 11` + 2 bytes | Buttons, big-endian mask, 1 is pressed |
| `03 12` + 1 byte | Status. Bit 1 set means low battery |
| `03 10` + 6 bytes | Firmware and hardware version |

Button bits from 0: up, down, left, right, left shoulder, top, bottom, left and
right action buttons, right shoulder, Start, Select, Start held, Select held.

Example: `02 1b 23 12 1b 22 03` is the payload `03 12 02`, low battery.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- The private service, escapes, report layouts and button bits, from the vendor app's code.
- The Bluetooth name `Gametel`. The vendor app looks for exactly this.
- Modes, button holds and PIN, from archived copies of the maker's support site.

**Maybe**

- The commands to the gamepad. The app defines them and never sends them.
- When the version report is sent.

**Not known**

- Whether the gamepad answers any host command.
- The Bluetooth name in each mode.
- When the feature report is sent.
- The HID report layout in gamepad and keyboard modes.
- Where a copy of the USB update tool can be found.

## References

- [Gametel user manual (ANRGAMETELB)](https://fccid.io/ANRGAMETELB/User-Manual/User-manual-1900048.pdf)
- [Pocket Gamer: hands-on with Gametel](https://www.pocketgamer.com/previews/hands-on-with-the-new-gametel-wireless-controller-for-android/)
- [BluezIME issue 180](https://github.com/KunYi/android-bluez-ime/issues/180)
