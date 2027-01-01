# Zeemote JS1

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (RFCOMM)
> **Manufacturer**: Zeemote
> **Manufacturer Status**: Abandoned

## Overview

A one-handed stick with four buttons for old phones. It sends what you press.
An iPhone app cannot use it, because it needs Bluetooth Classic.

## Setup and Pairing

- **JS1:** hold D for 3 seconds to turn it on.
- **JS1 H (Buffalo):** with it off, hold C and then hold D. This starts joystick mode.

Pair it in the phone's Bluetooth settings. Enter `0000` if asked. Then open
RFCOMM channel 1.

## Protocol

A message is a length, `a1`, a type and the data. The length does not count
itself.

| Message | Meaning |
|---|---|
| `08 a1 07` and six bytes | Buttons held: 0 A, 1 B, 2 C, 3 D. `fe` fills the rest. |
| `05 a1 08 00`, x, y | Stick, −128 to 127. Left and up are negative. |

One read can hold several messages.

## How sure are we?

**Well supported:** the button and stick messages. Two separate open drivers and
an owner's notes agree.

**Maybe:**

- Message `11` probably holds the battery voltage. Its layout is not known.
- The SteelSeries Free is probably related. One driver reads its buttons from message `1c`.

**Not known:** whether the controller accepts any message at all.

## References

- [Zeemote JS1 manual (FCC V7EJS1)](https://fccid.io/V7EJS1/User-Manual/Users-Manual-946147.pdf)
- [android-bluez-ime](https://github.com/kenkendk/android-bluez-ime)
- [EX Emulators: legacy controllers](https://explusalpha.com/contents/emuex/bluetooth-old)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/zeemote-js1.yaml)
