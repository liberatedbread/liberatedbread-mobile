# Yamaha digital pianos (Smart Pianist)

> **Status**: Spec Available (untested)
> **Protocol**: BLE MIDI, network MIDI, USB MIDI
> **Manufacturer**: Yamaha
> **Manufacturer Status**: Active

## Overview

Digital pianos that take standard MIDI over USB, Bluetooth or Wi-Fi.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Use a USB cable, Bluetooth if the panel shows the logo, or Yamaha's UD-WL01 Wi-Fi adapter.

## Pairing

Not recorded for MIDI.

## Protocol Summary

Standard MIDI. Over Bluetooth each message has two time bytes in front, for example
`80 80 90 3c 40` for middle C. To choose a sound, send controller 0, controller 32 and a
program change. The P-515 numbers are in the spec.

## How sure are we?

- **Good:** The MIDI messages and the P-515 sounds. Yamaha publishes them.
- **Maybe:** Bluetooth MIDI on each piano is assumed. The manual text seen describes Bluetooth sound.
- **Maybe:** A Bluetooth match only means some MIDI instrument.
- **Not known:** The Bluetooth names of the pianos.
- **Not known:** Whether each piano takes MIDI over Bluetooth, or only sound.
- **Not known:** The app's own extra messages.
- **Not known:** Factory reset.

See `device-specs/devices/yamaha-smart-pianist-pianos.yaml` for the full spec.
