# NUX Mighty guitar amps

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: NUX (Cherub Technology)
> **Manufacturer Status**: Active

## Overview

Practice amps and headphone amps with effects. They take normal MIDI over Bluetooth LE. Simple knobs are MIDI control changes. Presets and settings are system-exclusive messages. Two message families exist: an older one, and a newer one for the Plug Pro, Space and MkII models.

## Hardware

| Property | Value |
|----------|-------|
| Models | Mighty Plug, Plug Pro, Air, Space, Lite BT, 8BT, 20BT, 40BT |
| Radio | Bluetooth LE for control, Bluetooth audio for music |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The open-source app connects without a bond. The Bluetooth sound link is separate and is paired in the phone settings.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `03b80e5a-ede8-4b33-a751-6ce34ec4c700` | **MIDI over Bluetooth LE** | |
| `7772e5db-3868-4112-a1a9-f2669d106bf3` | MIDI messages | read, write_without_response, notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `set_gain` | `80 80 b0 4f {value}` | Amp gain. Older models. |
| `set_bass` | `80 80 b0 67 {value}` | Amp bass. Older models. |
| `set_middle` | `80 80 b0 68 {value}` | Amp middle. Older models. |
| `set_treble` | `80 80 b0 69 {value}` | Amp treble. Older models. |
| `set_amp_level` | `80 80 b0 51 {value}` | Amp level. Older models. |
| `set_gate_enabled` | `80 80 b0 16 {value}` | Noise gate. Older models. |
| `set_delay_enabled` | `80 80 b0 1c {value}` | Delay. Older models. |
| `set_reverb_enabled` | `80 80 b0 24 {value}` | Reverb. Older models. |
| `drums_on` | `80 80 b0 7a 7f` | Start the drum machine. Older models. |
| `drums_off` | `80 80 b0 7a 00` | Stop the drum machine. Older models. |
| `set_drum_style` | `80 80 b0 7b {value}` | Choose a drum pattern. Older models. |
| `set_drum_level` | `80 80 b0 7d {value}` | Drum volume. Older models. |
| `select_channel_plug_air` | `80 80 b0 31 {channel}` | Choose a channel on the Plug or Air. |
| `select_channel_lite_8bt` | `80 80 b0 4b {channel}` | Choose a channel on the Lite or 8BT. |
| `select_channel_20_40bt` | `80 80 b0 4e {channel}` | Choose a channel on the 20BT or 40BT. |
| `request_preset_plug_air` | `80 80 f0 00 11 22 30 00 70 06 {channel} 80 f7` | Ask for a stored preset on the Plug or Air. It comes in pieces. |
| `request_battery_plug_air` | `80 80 f0 00 11 22 30 00 70 05 42 00 00 00 00 80 f7` | Ask for the battery level on the Plug or Air. |
| `save_preset` | `80 80 b0 7f 7e` | Save the sound to the channel. Older models. **Advanced.** |
| `reset_presets` | `80 80 b0 7f 7f` | Put the factory presets back. Older models. **Advanced.** |

A control change is `80 80 b0`, the control number and a value from 0 to 127. Amp gain at half: `80 80 b0 4f 40`.

The full machine-readable spec is `device-specs/devices/nux-mighty-amps.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The MIDI service, the names and the control numbers. A working open-source app uses them.

**Maybes**:

- The level control on the Lite, which may use another number.
- Channel change on the newer models.

**Not known**:

- How the sound editor values map to real units.
- The preset layout of the newer models.

## References

- [Mightier Amp](https://github.com/tuntorius/mightier_amp)
- [NUX MIDI Footswitch](https://github.com/MicroMidi/NUX-MIDI-Footswitch)
