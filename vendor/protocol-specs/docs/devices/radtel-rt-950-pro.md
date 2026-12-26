# Radtel RT-950 Pro (programming cable)

> **Status**: Identify-only (not tested on hardware here)
> **Protocol**: Serial over the USB programming cable, 115200 baud
> **Manufacturer**: Radtel
> **Manufacturer Status**: Active

## Overview

The RT-950 Pro is a handheld two-way radio with APRS and GPS. Its programming cable
gives access to the channels, zone names and settings, so you can back the radio up
without Radtel's software.

**This page only covers reading.** Older units have 960 channels instead of 990 and
appear to keep calibration data where newer ones keep channels, so a careless write
could harm the radio.

It is for the Pro. The plain RT-950 is a different radio inside.

Machine-readable spec: `device-specs/devices/radtel-rt-950-pro.yaml`.

## Reading it

Close CHIRP and Radtel's software first, then send these in order:

| Step | Send | Reply |
|------|------|-------|
| Start | `PROGRAMBT9000U` | `06` |
| Bands | `F` | 16 bytes |
| Model | `M` | `RT-950`, padded to 12 characters |
| Choose a key | `53 45 4E 44 20 01 01`, then 18 zero bytes | `06` |
| Read 128 bytes | `52`, address (high byte first), `80` | the same 4 bytes, then the data |
| Read APRS settings | `54 00 00 80` | the same 4 bytes, then the data |
| End | `E` | none |

Do not skip the model step: without it the radio ignores the next one.

The data is scrambled with the key `43 4F 20 37`. XOR each byte with the key byte in
the same position, repeating every four. Leave a byte alone if it is `00` or `FF`, if
it equals the key byte or its complement, or if the key byte is `20`. This is not
security, since the program reading the radio picks the key.

## Channels

Channels start at address `0000`, 32 bytes each. An empty one starts with `FF`.

| Byte | Meaning |
|------|---------|
| 0–3 | Receive frequency, BCD, low byte first, in 10 Hz steps |
| 4–7 | Transmit frequency, the same way |
| 8–11 | Receive and transmit tones |
| 14 | Power, low four bits: 0 high, 1 medium, 2 low |
| 15 | Flags: narrow, busy lockout, scan, AM |
| 20–31 | Name, padded with `FF` |

For example, 146.52 MHz is stored as `00 20 65 14`. The spec lists the other areas.

A backup can hold your callsign and private channels. Treat it as personal.

## Replacement firmware

See [Custom Firmware You Can Load Yourself](../custom-firmware.md).

## References

- [CHIRP pull request 1778](https://github.com/kk7ds/chirp/pull/1778), which adds this radio to CHIRP
