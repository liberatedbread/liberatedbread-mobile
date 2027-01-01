# Fender Tone Master Pro

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth LE, framed protocol buffers
> **Manufacturer**: Fender
> **Manufacturer Status**: Active

## Overview

A floor unit for guitar with amplifier models, effects, a looper and a tuner. The phone
app controls it over Bluetooth LE. Fender does not publish the protocol. We read it from
the app, which has the whole message list inside.

The machine-readable spec is
[`fender-tone-master-pro.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/fender-tone-master-pro.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Advertised service | `34de02d0-e323-4710-8966-8e756c40dd0f` |
| Manufacturer data | Company `0x0410`, then a model id in ASCII |
| Control service | `0c8d4c4d-27c4-4139-b052-be1bfb9a2ba3` |
| Write to | `e9dd73ec-6030-4c1e-aca4-ddaa6f41d0e6`, without response |
| Notifications | `21c9812e-9550-4b39-9dcb-c96e7bb19d0c` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | `plaintext` |
| Confidence | Medium |

Bluetooth is **off** by default. Turn it on in Global Settings, Bluetooth.

**Factory reset:**

- *Reset pinhole*: Turn the unit off. Hold a paper clip in the RESET pinhole while you turn the unit on.
- *Menu*: Open Global Settings, User Preferences, then Factory Reset.

Erases all presets and settings. Back them up first.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| Confidence | Low |

The app never asks for a bond. If the unit demands one is not known.

## Protocol Summary

Each frame is one byte for the type, two bytes big-endian for the length, and up to
179 bytes of a protocol buffer. `0x35` is a whole message or the last part, `0x33` is the
first part and `0x34` a middle part. There is no checksum.

| Action | Frame |
|---|---|
| Open the session | `35 00 06 22 04 0a 02 08 01` |
| Keep alive, after 0.25 s of silence | `35 00 06 22 04 22 02 08 01` |
| Load preset slot 5 | `35 00 06 12 04 52 02 30 05` |

The spec also has the tuner, the looper, scenes, songs and tempo. Presets are JSON.

!!! danger "Messages to leave alone"

    The factory test messages can program chips. Factory reset erases all presets.
    The Wi-Fi message sends your password in the clear.

## How sure are we?

- **Well supported:** the UUIDs, the frame and the message numbers. They are in the
  app, and we read the message list two times. All example bytes were made by us, not captured.
- **Fuzzy:** if slots and scenes count from 0 or 1, and what the list, tab and state
  numbers mean.
- **Not known:** if the unit asks for Bluetooth bonding, and who asks for the larger MTU
  that the 182-byte frames need.

The worked examples are checked by
[`test_fender_tone_master_pro_spec.py`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/tests/test_fender_tone_master_pro_spec.py).

## References

- [Tone Master Pro owner's manual (firmware 1.2.55)](https://www.fmicassets.com/Damroot/Original/10018/OM_2274900000_Tone-Master-PRO_English.pdf). Tone Master Pro. Bluetooth menu and reset pinhole.
- [Firmware and app release notes](https://www.fmicassets.com/Damroot/Original/10045/ReleaseNotes_Tone-Master-Pro-and-Pro-Control_All-Releases.pdf). Lists the MIDI control numbers.
