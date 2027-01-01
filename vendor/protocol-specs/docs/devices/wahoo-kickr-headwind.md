# Wahoo KICKR HEADWIND

> **Status**: Spec Available (untested)
> **Protocol**: BLE, one vendor characteristic
> **Manufacturer**: Wahoo Fitness
> **Manufacturer Status**: Active

## Overview

A floor fan for indoor cycling. You can set its speed and mode over Bluetooth
with no account and no Wahoo app. Look for a name that starts with `HEADWIND`.
The vendor service is reported not to be in the advertisement, so do not filter
a scan on it.

A command can start the blade from across the room. Clear the grille first.

## Setup and Pairing

Press the fan's power button, connect, and subscribe. No pairing is known to be
needed. Holding the power button until the LED blinks pairs a heart-rate or
speed sensor to the fan. It is not for phones.

## Protocol

Service `a026ee0c-0a7d-4ab3-97fa-f1500f9feb8b`, characteristic
`a026e038-0a7d-4ab3-97fa-f1500f9feb8b`. There is no checksum.

| Write | Meaning |
|---|---|
| `04 <mode> 00 00` | Mode: 1 off, 2 heart rate, 3 speed, 4 manual, 5 sleep |
| `02 <0-100> 00 00` | Speed in percent, in manual mode only |

Setting a speed does not switch to manual. Send mode 4, wait for the reply, then
send the speed.

| Notification | Meaning |
|---|---|
| `fd 01 <speed> <mode>` | State, sent repeatedly. Can lag. |
| `fe 02 ?? <speed>` | Speed command accepted |
| `fe 04 ?? <mode>` | Mode command accepted |
| `fe 01 <speed>` | Answer to the query `01` |
| `fe 03 <mode>` | Answer to the query `03` |

## How sure are we?

**Well supported:** the characteristic, both writes, and both message shapes.
A working third-party client and the vendor app agree.

**Maybe:**

- The queries `01` (speed) and `03` (mode) and their answers are in the app, but nobody recorded a reply.
- Mode 5 is called "sleep" by the client. What it does is not described.
- The bytes shown as `??` are a result code with unknown values.
- The app also reads a longer state, `fd 02`, with five pairs of bytes.
- Firmware 2.0.43 and later can mix sensors. How that is sent is not known.

## References

- [HEADWIND quick start guide](https://www.wahoofitness.com/media/wysiwyg/instructions/Wahoo_KICKR_HEADWIND_QSG.pdf)
- [tailwind](https://github.com/tuna-f1sh/tailwind)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/wahoo-kickr-headwind.yaml)
