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

It is for the Pro. The plain RT-950 is a different radio inside. Radtel's own
configuration lists the same opening steps for it, but a different memory layout and
no APRS block. Nobody has recorded what it replies.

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

CHIRP refuses the radio if the bands reply is not the one in the spec. Whether other
firmware versions reply differently has not been tested.

The data is scrambled with the key `43 4F 20 37`. XOR each byte with the key byte in
the same position, repeating every four. Leave a byte alone if it is `00` or `FF`, if
it equals the key byte or its complement, or if the key byte is `20`. This is not
security, since the program reading the radio picks the key. The spec lists all 20
keys and how the frame chooses one.

## Over Bluetooth

This comes from other people's programs and has not been tried here. The radio's
Bluetooth carries the same session as the cable.

1. Turn on Bluetooth in the radio's menu and connect. The radio is reported to show up
   as `walkie-talkie`. Other radios use that name too, so check the model reply.
2. In service `0000ffe0-0000-1000-8000-00805f9b34fb`, turn on notifications for
   `0000ffe1-0000-1000-8000-00805f9b34fb`. This is the data channel.
3. Write 20 bytes, with response, to `0000ff31-0000-1000-8000-00805f9b34fb`:
   `3F 3F 3F 3F 02`, then any 15 bytes. This sets the Bluetooth module's serial speed
   for the connection. A radio with Radtel's firmware probably stays silent without it.
4. Throw away the 20-byte answer, which starts `21 21 21 21`.
5. Send the steps in the table above, at most 20 bytes per write.

Do not send AT commands to `0000ff31-0000-1000-8000-00805f9b34fb`. They can
reconfigure or reset the module.

## Channels

Channels start at address `0000`, 32 bytes each. An empty one starts with `FF`.

| Byte | Meaning |
|------|---------|
| 0–3 | Receive frequency, BCD, low byte first, in 10 Hz steps |
| 4–7 | Transmit frequency, the same way |
| 8–11 | Receive and transmit tones |
| 12 | Signalling code, low four bits |
| 13 | PTT ID, lowest two bits |
| 14 | Power, low four bits: 0 high, 1 medium, 2 low. Scramble, high four bits: 0 off, 1–8 |
| 15 | Flags: frequency-hopping learn, narrow, encryption, busy lockout, scan, AM |
| 16–19 | Frequency-hopping code, low byte first, then `A0` if one is set |
| 20–31 | Name, padded with `FF` |

For example, 146.52 MHz is stored as `00 20 65 14`. The spec lists the other areas.
The three VFO records use a different layout, with one decimal digit per byte.

## If you write your own tool

- `7C00`–`7FFF`, `9080`–`90FF` and everything from `E000` up should never be written.
  Do not read from `E000` up either: it may hold calibration data.
- `7800`–`7BBF` holds channels 961–990 only on 990-channel firmware. On 960-channel
  firmware it may be calibration data.
- Write `8000`–`80FF` back as a whole. Writing only the first half once made the radio
  erase the second.
- No way to read the firmware back was found, so you cannot save it before an update.
  Firmware files for the RT-950 and the RT-950 Pro are not interchangeable.

A backup can hold your callsign and private channels. Treat it as personal.

## Replacement firmware

See [Custom Firmware You Can Load Yourself](../custom-firmware.md).

## References

- [CHIRP pull request 1778](https://github.com/kk7ds/chirp/pull/1778), which adds this radio to CHIRP
