# Neo Smart Blinds Blue motors and Blue Link

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Neo Smart Blinds
> **Manufacturer Status**: Active

## Overview

Bluetooth blind motors, and the Blue Link plug-in module that adds Bluetooth to other Neo motors. Opening, closing, stopping and going to a position are fixed seven-byte writes. The motor reports position and battery, also in its advertisement.

## Hardware

| Property | Value |
|----------|-------|
| Models | TM-WB wand motors and other Neo motors with a Blue Link L-B200 |
| Radio | Bluetooth LE. Blue Link plugs into the motor head |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | medium |

**Factory reset**: Not found in our sources.

## Pairing

The app has no bonding step and no password. Anyone in range can move the blind. The pair_mode flag is about pairing remote controls.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | **Motor control (Nordic UART)** | |
| `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | Commands | write |
| `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | Messages from the motor | notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `open` | `9a 00 00 00 0a dd d7` | Open the blind fully. **Advanced.** |
| `close` | `9a 00 00 00 0a ee e4` | Close the blind fully. **Advanced.** |
| `stop` | `9a 00 00 00 0a cc c6` | Stop moving. |
| `favorite` | `9a 00 00 00 0a aa a0` | Go to the saved favourite position. **Advanced.** |
| `step_up` | `9a 00 00 00 0a 0d 07` | Move up one small step. **Advanced.** |
| `step_down` | `9a 00 00 00 0a 0e 04` | Move down one small step. **Advanced.** |
| `set_position` | `9a 00 00 00 dd {position} {checksum}` | Go to a position, in percent closed. **Advanced.** |
| `request_status` | `9a 00 00 00 cc cc 00` | Ask for a status message. |
| `request_motor_info` | `9a 00 00 00 cc ce 02` | Ask for the motor type, voltage and speed. |
| `request_mac` | `81 00 00 00 00 00 00` | Ask for the Bluetooth address. |
| `request_firmware` | `82 00 00 00 00 00 00` | Ask for the firmware version. |
| `jog` | `85 00 00 00 00 00 00` | Make the blind jog so you can tell which one it is. **Advanced.** |
| `ping` | `80 00 00 00 00 00 00` | Called a ping in the app. What comes back is not recorded. |
| `set_up_limit` | `9a 00 00 00 fa dd 27` | Save the upper end stop. **Advanced.** |
| `set_down_limit` | `9a 00 00 00 fa ee 14` | Save the lower end stop. **Advanced.** |
| `clear_up_limit` | `9a 00 00 00 fa d1 2b` | Probably clears the upper end stop. The meaning is inferred from its short code. **Advanced.** |
| `clear_down_limit` | `9a 00 00 00 fa d2 28` | Probably clears the lower end stop. The meaning is inferred from its short code. **Advanced.** |
| `reverse_direction` | `9a 00 00 00 d6 02 d4` | Swap the motor direction. **Advanced.** |
| `set_clock` | `83 {year} {month} {day} {hour} {minute} {second} {weekday} {utc_offset}` | Set the clock used for schedules. **Advanced.** |
| `clear_schedules` | `89 01 01 00` | Delete all stored schedules. **Advanced.** |

A command is `9a 00 00 00`, a group byte, a value and the XOR of bytes 1 to 5. To go to 50 percent closed: `9a 00 00 00 dd 32 ef`.

The full machine-readable spec is `device-specs/devices/neo-smart-blinds-blue.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The open, close, stop, step and position writes. They are literal in the app and their checksums work out.
- The status layout. The app reads it and also builds it for its simulated motor.

**Maybes**:

- The two clear-limit commands. Their meaning comes only from a short code.
- That every motor puts its status in the advertisement. The app can read it there, but falls back to asking.

**Not known**:

- What the lv, fu and fd commands of the app do (9a 00 00 00 bb bb 00, 9a 00 00 00 fa d3 29 and 9a 00 00 00 fa d4 2e). One app calls the first one leaving channel mode.
- What the spare byte of the motor info holds.
- Whether the service is in the advertisement.

## References

- [Blue Link installer's guide](https://neosmartblinds.com/files/Blue_Link_Installers_Guide_EN_FR.pdf)
- [Neo wand motor manual (PDF)](https://neosmartblinds.com/files/Neo_Blue_Motors_TM-WB_EN.pdf)
- [neosmartblue-ha](https://github.com/ikifar2012/neosmartblue-ha)
