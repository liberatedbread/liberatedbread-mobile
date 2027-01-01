# AliveCor KardiaMobile 6L and KardiaMobile Card

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: AliveCor
> **Manufacturer Status**: Active

## Overview

Pocket ECG recorders that stream samples over Bluetooth. The older one-lead KardiaMobile has no
radio and uses sound, so it is not covered.

Readings are not a diagnosis. Do not use them to decide on treatment.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Account | Not needed on the Bluetooth side |
| Unlock | A code made from the advertised name |
| Confidence | medium (not tried by this project) |

Touch the electrodes to wake the recorder, connect, write a start command with the unlock code,
then listen for samples.

## Pairing

The app asks the phone to pair. We do not know if the recorder insists on it.

## Protocol Summary

| Model | Service | Commands | Samples |
|---|---|---|---|
| 6L family | `ac060001-328c-a28f-9846-5a8aa212661b` | `ac060002-328c-a28f-9846-5a8aa212661b` | `ac060003-328c-a28f-9846-5a8aa212661b` |
| Card | `ac010001-328c-a28f-9846-5a8aa212661b` | `ac010002-328c-a28f-9846-5a8aa212661b` | `ac010003-328c-a28f-9846-5a8aa212661b` |

A start command is text: `M1` to `M4`, a space, `K`, and 16 hex digits. The digits are the start
of SHA-256 over `Triangle` plus the advertised name. For the name `Kardia6L` a two-channel start
is `M2 Kd8a179a137775575`. The answer is one byte, and 1 means success.

See `device-specs/devices/alivecor-kardia.yaml` for the full spec.

## How sure are we?

The services, the start text and the unlock code are read straight from the maker's app. The
layout of the samples is a good guess. The scale is unknown, so values stay raw. Nobody here has
tried a recorder.

## References

- [kardiamobile-6l-bluetooth-reverse-engineer](https://github.com/joelparkerhenderson/kardiamobile-6l-bluetooth-reverse-engineer)
- [kardiadecode](https://github.com/joshuamcateer/kardiadecode)
