# Dreem 2 EEG Headband

> **Status**: Identify only (unverified, thin evidence)
> **Protocol**: BLE and Wi-Fi
> **Manufacturer**: Dreem (now Beacon Biosignals)
> **Manufacturer Status**: Consumer product ended

## Overview

Dreem 2 is a sleep headband with EEG electrodes, bone-conduction sound,
Bluetooth and Wi-Fi. Very little is known about its local interface. One
person read a live, low-quality brain-wave stream from a **Dreem 1**. That it
works on a Dreem 2 is only expected.

Control is not known. Night recordings went over Wi-Fi to the maker's
servers, and no local way to read them is known.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE and Classic, Wi-Fi |
| Button | One power button |
| Status light | Blue: enough charge. Orange: charge it |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | The original app needed an account and Wi-Fi |
| Advertised | Unknown |
| Confidence | low |

**Factory reset** (from the manual): hold the button for 30 seconds.

!!! warning "Do not reset without a working app"
    The manual says the headband must be updated after a reset and may not
    work at all without it. The update came from the maker's service.

## Pairing

Press the power button briefly. Bluetooth turns off while the headband
records. The bonding method is unknown.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000d300-0000-1000-8000-00805f9b34fb` | Live stream service | |
| `0000d301-0000-1000-8000-00805f9b34fb` | EEG fitting stream | notify |

The stream is probably a run of four-byte records: three 8-bit samples and a
channel number. The author estimated four channels at about 150 samples a
second.

Seven start-up writes came first. They held that owner's identity, location
and server settings, so this page leaves them out. You would need to record
what the official app sends to your own headband.

See `device-specs/devices/dreem-2-headband.yaml` for the full
machine-readable spec.

## How sure are we?

- **Seen once, on a Dreem 1**: the service and the stream characteristic.
- **Guesses**: the record format, the channel numbers and the sample rate.
- **From the manual**: the button steps. Not tried here.
- **Unknown**: everything about the Dreem 2's own Bluetooth interface.

## References

- [jabituyaben/DreemEEG](https://github.com/jabituyaben/DreemEEG)
- [A closer look at the Dreem EEG Headband](https://www.majorinput.co.uk/post/a-closer-look-at-the-dreem-eeg-headband)
- [Dreem headband user manual (PDF)](https://manuals.plus/m/8635fa041221102adcc5648106c8ba77439d978b4aa37d2507f335a80cb190d4.pdf)
