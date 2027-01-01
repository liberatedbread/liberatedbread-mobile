# BowFlex C6 / Schwinn IC4

> **Status**: Spec Available (C6 layout checked against recordings; untested here)
> **Protocol**: BLE, standard Fitness Machine
> **Manufacturer**: BowFlex (formerly Nautilus)
> **Manufacturer Status**: Active

## Overview

An indoor bike that sends speed, cadence, power and heart rate over standard
Bluetooth. No account is needed. The name is `IC Bike`. The resistance knob is
mechanical, so nothing here can turn it.

Older machines are in [Nautilus and Schwinn consoles](nautilus-schwinn-consoles.md).
The C7, VeloCore and M9 are touchscreen computers and do not belong here.

## Setup and Pairing

Hold the Bluetooth button for 3 seconds to pair an app. A quick press is for a
heart-rate strap. Hold RESET for 3 seconds to reset the console.

## Protocol

Subscribe to `00002ad2-0000-1000-8000-00805f9b34fb`. The C6 sends 9 bytes, low
byte first:

| Byte | Field | Scale |
|---|---|---|
| 0-1 | Flags, always `44 02` | |
| 2-3 | Speed | 0.01 km/h |
| 4-5 | Cadence | 0.5 rpm |
| 6-7 | Power, signed | 1 W |
| 8 | Heart rate | 1 bpm, 0 means no sensor |

`44 02 fc 08 6a 00 50 00 00` is 23.00 km/h, 53 rpm, 80 W and no heart rate.

The bike also has standard Cycling Speed and Cadence on
`00002a5b-0000-1000-8000-00805f9b34fb`.

## Other JRNY machines

The vendor app treats IC Bike SE (`ICSE`), Max Trainer SE (`QMSE`) and Schwinn
190 to 590 (`SCH_…`) as the same kind of console. The spec also lists the
services that older and newer JRNY machines advertise, so a scanner can name
them. Their messages are not decoded.

## How sure are we?

**Well supported:** the C6 frame. All 450 recorded frames fit it. The
speed-and-cadence frames decode to sensible values too.

**Maybe:**

- The Schwinn IC4. One open-source app treats it as the same bike. No recording was found.
- The SE and Schwinn consoles. The names come from the vendor app. Their fields were not seen.
- What the C6 does with control writes.
- The framing of the older vendor link. It was read from code and not checked.

## References

- [BowFlex C6 manual](https://download.bowflex.com/supportdocs/AM_OM/Bowflex/BFX.C6.AM.OM.WARR.global.EN.pdf)
- [BowflexC6 bridge and logs](https://github.com/pocable/BowflexC6)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/bowflex-c6-schwinn-ic4.yaml)
