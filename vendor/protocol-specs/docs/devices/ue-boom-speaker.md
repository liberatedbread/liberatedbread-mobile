# Ultimate Ears BOOM speakers

> **Status**: Spec Available (untested)
> **Protocol**: BLE and Bluetooth Classic (SPP)
> **Manufacturer**: Ultimate Ears (Logitech)
> **Manufacturer Status**: Active

## Overview

Portable Bluetooth speakers. A paired phone can switch one on or off over Bluetooth LE and read
its battery. Older models also take commands over a serial channel.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `bt_classic_pairing` |
| Confidence | medium (not tried here) |

Pair it once as a speaker. Write down the phone's own Bluetooth address, because the power command carries it.

## Pairing

Hold the Bluetooth button until you hear the tone. The speaker only obeys power commands that carry an address it knows.

## Protocol Summary

| Write to | Bytes | Meaning |
|---|---|---|
| `c6d6dc0d-07f5-47ef-9b59-630622b01fd3` | paired address, `01` | On (older speakers) |
| the same | paired address, `02` | Off |
| `5e9bf2a8-f93f-4481-a67e-3b2f4a07891a` | `02 02 02 02 02 02 ff` | On (newer speakers) |

The battery is the standard `2a19`. Serial frames are: length of the rest, command number (two
bytes, high byte first), data. `02 01 6b` makes the speaker say its battery level.

## How sure are we?

- **Good:** power on, power off and battery on a BOOM 2. Three people did it.
- **Good:** the serial frame. It is in the app and in an open project.
- **Maybe:** The newer speakers' power command has only been read in the app.
- **Maybe:** The service that holds the older power characteristic is a guess.
- **Maybe:** Code 0 (deep sleep) was never described.
- **Not known:** The service UUID around the older power characteristic.
- **Not known:** The feature numbers that newer speakers use in messages.
- **Not known:** Whether BOOM 3 and later accept the older power command.
- **Not known:** Any way to reset a speaker to factory settings.

See `device-specs/devices/ue-boom-speaker.yaml` for the full spec.
