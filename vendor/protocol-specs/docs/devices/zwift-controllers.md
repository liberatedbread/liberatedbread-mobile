# Zwift Click, Play and Ride controllers

> **Status**: Spec Available (from open-source clients; untested here)
> **Protocol**: BLE, type byte plus protobuf
> **Manufacturer**: Zwift
> **Manufacturer Status**: Active

## Overview

Handlebar buttons for indoor cycling. All of them share one service. Tell them
apart by the first byte of the manufacturer data (company `0x094A`):

| Byte | Controller |
|---|---|
| `02` / `03` | Play right / left |
| `0e` | Play with firmware 2 |
| `07` / `08` | Ride right / left |
| `09` | Click V1 |
| `0a` / `0b` | Click V2 right / left |

## Setup and Pairing

Press the power or Z button. The LED flashes blue. Close Zwift and the
Companion app, because a controller takes one connection. On a Ride, connect to
the left side only. There is nothing to pair.

A left Click V2 and newer Ride firmware stop working with other apps unless the
Zwift app was connected within about a day. Connect once with Zwift to wake
them. No other method is recorded here.

## Protocol

Service `00000001-19ca-4651-86e5-fa29dcdd09d1`. Newer Ride firmware uses
`0000fc82-0000-1000-8000-00805f9b34fb` with the same characteristics.

1. Subscribe to `00000002-19ca-4651-86e5-fa29dcdd09d1` (buttons) and
   `00000004-19ca-4651-86e5-fa29dcdd09d1` (replies).
2. Write `RideOn` to `00000003-19ca-4651-86e5-fa29dcdd09d1`. For a Click V2 add
   `02 03`.
3. Read button messages. **0 means pressed.**

| Message | Meaning |
|---|---|
| `37 08 00 10 01` | Click V1 plus |
| `37 08 01 10 00` | Click V1 minus |
| `37 08 01 10 01` | Click V1 released |
| `07 …` | Play buttons and paddle |
| `23 …` | Ride buttons and paddles |
| `19 10 5d` | Battery 93% |
| `15` | Nothing changed |

Play can encrypt its messages, but only if the client sends a key. A plain
`RideOn` gives plain messages. The spec has the key steps for anyone who needs
them.

## How sure are we?

**Well supported:** the services, the greeting, the Click and Play messages.
Working open-source clients use them.

**Maybe:**

- The Ride button map. Two sources disagree from the Z button upward. Press each button once and check.
- The Click V2 type bytes. The client that lists them is not certain.
- The Play encryption counter order. The code and a recording differ. Use the bytes as received.
- How the daily permission works. Nobody has published that.
- What characteristic `00000006-19ca-4651-86e5-fa29dcdd09d1` does.

## References

- [BikeControl](https://github.com/OpenBikeControl/bikecontrol)
- [zwiftplay](https://github.com/ajchellew/zwiftplay)
- [Connecting to Zwift Play controllers](https://www.makinolo.com/blog/2023/10/08/connecting-to-zwift-play-controllers/)
- [Zwift Ride protocol](https://www.makinolo.com/blog/2024/07/26/zwift-ride-protocol/)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/zwift-controllers.yaml)
