# Peloton Bike (PL-01) Sensor Cable

> **Status**: Identify-only (not tested on hardware)
> **Protocol**: Wired serial, 19200 baud, RS-232 style levels
> **Manufacturer**: Peloton
> **Manufacturer Status**: Active

## Overview

The original Peloton Bike sends cadence, power and resistance to its screen over a
short cable. A small adapter can listen in and pass the numbers to any app, with no
membership. Bike+ and later models differ.

Machine-readable spec: `device-specs/devices/peloton-bike-pl01.yaml`.

!!! danger "Not a 3.3 V or 5 V signal"
    The line was measured at about −5.5 to −6 V, inverted. A plain USB-to-TTL cable
    is the wrong part. Use an RS-232 level converter and check with a meter first.

## Wiring

| Plug contact | Carries |
|--------------|---------|
| Tip | Screen to bike |
| First ring | Bike to screen |
| Second ring | Ground |

Listen on the bike-to-screen line and leave the screen connected, because it asks the
questions. Do not send.

## Messages

| Value | Request | Example reply | Meaning |
|-------|---------|---------------|---------|
| Cadence | `F5 41 36 F6` | `F1 41 03 35 37 30 D1 F6` | 75 rpm |
| Power | `F5 44 39 F6` | `F1 44 04 34 33 32 31 03 F6` | 123.4 W |
| Resistance | `F5 4A 3F F6` | `F1 4A 04 36 35 34 30 0E F6` | sensor value 456 |

A reply is `F1`, type, length, digits, checksum, `F6`. The digits are ASCII with the
last digit first. The checksum is the low byte of the sum of everything before it.
The one exception is the bike ID reply at power-on (type `FB`), which is binary, not digits.

Resistance is a sensor value, not a percentage. At power-on the bike sends a table of
31 values that maps it to 0–100 %, and each bike has its own. Connect the listener before
the screen starts, because the table has only been seen then.

Speed and distance are not on the cable. Software estimates them from power.

## How far this is checked

The research behind this page decoded all 8,420 messages in another project's ride
recording with these rules. This project has not connected a bike.

## References

- [PeloMon part I: decoding](https://ihaque.org/posts/2020/10/15/pelomon-part-i-decoding-peloton/)
- [PeloMon part III: hardware](https://ihaque.org/posts/2020/12/28/pelomon-part-iii-hardware/)
