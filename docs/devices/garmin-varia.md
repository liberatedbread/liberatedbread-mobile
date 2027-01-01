# Garmin Varia rear radar

> **Status**: Spec Available (from open projects; untested here)
> **Protocol**: BLE
> **Manufacturer**: Garmin
> **Manufacturer Status**: Active

!!! warning
    Do not rely on this data to stay safe on the road. Vehicles can be missed,
    late or wrong. A silent display can also mean that the link has failed.

## Overview

A radar on the back of a bike that reports vehicles behind you. There are two
streams:

| Stream | Characteristic | Gives | Needs |
|---|---|---|---|
| V1 | `6a4e3203-667b-11e3-949a-0800200c9a66` | ID and distance | Nothing |
| V2 | `6a4e3204-667b-11e3-949a-0800200c9a66` | Position, speed, class | A bond and a start-up exchange |

**Use V1.** V2 can be decoded, but the bytes that start it are not published.

## Setup and Pairing

For V1, turn the radar on, connect and subscribe. On a RearVue 820 this locks
the radar to V1 until you turn it off and on.

For the light or V2, pair first. Turn the radar off, then hold the button for
2 seconds. Use the phone's Bluetooth settings. To clear
every pairing, or to wake a stuck radar, hold the button for 8 seconds (RTL515,
RVR315) or 10 seconds (820, eRTL615).

## Protocol

**V1.** One byte is a heartbeat. Otherwise each vehicle has three bytes: ID
(bit 7 set), distance in metres, and an unknown flag. Skip an entry if the ID is
below `80` or is `fd`, or if the distance is `ff`.

**V2.** A two-byte header, then nine bytes per vehicle. The spec has the
layout and an example: a vehicle 45.6 m behind, 1.5 m to the right, closing at
5 m/s.

**Tail light (820).** Write `06 09 01` and a mode to
`6a4e2f11-667b-11e3-949a-0800200c9a66`: `11` solid, `12` peloton, `13` day
flash, `14` night flash, `1f` off.

**Front camera light.** It uses `07 00` and a number from 1 (high) to 6 (off).
Day and night flash are the other way round from the 820. Part of its start-up
exchange is not published.

## How sure are we?

**Well supported:** both radar layouts on the RearVue 820, and its tail light.
They come from recordings of a real one, on firmware 6.70.

**Maybe:**

- RTL515 and RTL516. One small client reads V1 from them. Nobody has published a recording.
- The settings command and the operating states. Only one client has them.
- The custom light pattern. Do not send it.

**Where sources disagree:** an older client reads the V2 position high byte
first, swaps the two speeds and uses mph. The recordings say low byte first and
m/s. Another client shows the third V1 byte as a speed. It is only ever 0 or 1.

**Not known:** anything on the air from the RVR315, RCT715 or eRTL615.

## References

- [bike-radar-docs](https://github.com/partymola/bike-radar-docs)
- [radarble](https://github.com/rale/radarble)
- [variaconnector](https://github.com/hansbakker/variaconnector)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/garmin-varia.yaml)
