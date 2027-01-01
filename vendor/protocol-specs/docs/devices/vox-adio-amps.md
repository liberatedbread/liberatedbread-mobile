# VOX Adio amplifiers

> **Status**: Spec Available (untested)
> **Protocol**: BLE (MIDI), USB MIDI
> **Manufacturer**: VOX (KORG)
> **Manufacturer Status**: Active

## Overview

Guitar and bass amplifiers. Gain, tone, effects and stored sounds can be set with MIDI messages over Bluetooth or USB.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Connect to `Adio Air GT MIDI` and allow pairing.

## Pairing

No code. Sound over Bluetooth is a separate connection with its own pairing.

## Protocol Summary

Messages follow the MIDI standard for makers' own messages:

`f0 42 30 00 01 41 | function | data | f7`

Over Bluetooth, put `80 80` in front and `80` before the closing `f7`. Example: gain 5.0 is
`41 04 00 32 00`.

## How sure are we?

- **Good:** The messages and values. They come from VOX's own document.
- **Maybe:** The name of the Adio Air BS is inferred from the GT.
- **Not known:** The exact Bluetooth name of the Adio Air BS.
- **Not known:** The buttons for a factory reset.
- **Not known:** Whether VX II, VX50 and Cambridge50 use similar messages.

See `device-specs/devices/vox-adio-amps.yaml` for the full spec.
