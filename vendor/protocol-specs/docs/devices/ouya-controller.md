# OUYA Game Controller

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic HID
> **Manufacturer**: OUYA Inc. (later Razer)
> **Manufacturer Status**: Shut down

## Overview

The gamepad of the 2013 OUYA console. It is a standard Bluetooth gamepad and works without the console or its closed service.

The machine-readable spec is `device-specs/devices/ouya-controller.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Name | `OUYA Game Controller` |
| IDs | 2836:0001 |
| FCC ID | M6E-FOGE3B0 |
| Power | 2 x AA under the side plates |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. Hold the system button until only the two middle lights flash.
2. Pair in the host's Bluetooth settings.

**Factory reset:** No reset procedure was found.

**Rebinding:** Hold the system button again to pair with another host.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `unknown` |
| Bonding | required |
| Confidence | low |

No source mentions a PIN.

## Protocol Summary

These are joystick numbers as SDL shows them, not positions in the report.

| Number | Button |
|--------|--------|
| 0, 1, 2, 3 | O, U, Y, A |
| 4, 5 | Left and right shoulder |
| 6, 7 | Left and right stick press |
| 8, 9, 10, 11 | D-pad up, down, left, right |
| 14 | System button |

Axes 0 and 1 are the left stick, 2 the left trigger, 3 and 4 the right stick.
The right trigger is button 13 on Windows and axis 5 on Linux.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Name, IDs and button numbers, from SDL.

**Maybe**

- The pairing hold, which comes from players.
- The touchpad showing as a separate mouse.
- Trouble on Android 12 and later, from one note.

**Not known**

- The HID report descriptor and byte layout.
- How the touchpad reports.
- Whether the silver and black versions differ.
- Whether any host asks for a PIN.

## References

- [PCGamingWiki: OUYA controller](https://www.pcgamingwiki.com/wiki/Controller:OUYA)
- [SDL controller database](https://github.com/libsdl-org/SDL/blob/main/src/joystick/SDL_gamepad_db.h)
- [FCC statements for the OUYA controller](https://fccid.io/M6E-FOGE3B0/User-Manual/User-Manual-Statements-pdf-1921461.pdf)
- [CNET: Razer closes OUYA](https://www.cnet.com/tech/gaming/razer-will-pull-the-plug-on-ouya-gaming-console-on-june-25/)
