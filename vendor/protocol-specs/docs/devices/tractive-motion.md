# Tractive MOTION Pet Activity Tracker

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (length-prefixed messages)
> **Manufacturer**: Tractive
> **Manufacturer Status**: Product and app withdrawn

## Overview

The Tractive MOTION (TRAPB1) is a Bluetooth collar tag that records a pet's
activity, light and temperature for about seven days. It has no GPS, and
Tractive's GPS trackers are different products. The app has left the stores,
so a local client is the only way to read a tag.

## Hardware

| Property | Value |
|----------|-------|
| Model | TRAPB1 |
| Radio | Bluetooth LE |
| Power | Rechargeable over USB |
| Memory | About 7 days |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised | Probably service `6e400002-b5a3-f393-e0a9-e50e24dcca9e`; name unknown |
| Confidence | low |

Hold the button for 3 seconds to switch the tag on.

**Factory reset** (from the manual): hold the main button, press the reset
button on the back briefly with a pen tip, and release the main button when
the display turns off. What it erases is not stated.

## Pairing

Unknown. The manual says the phone pairs by itself.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | Service | |
| `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | Commands | write |
| `6e400004-b5a3-f393-e0a9-e50e24dcca9e` | Answers | notify |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery level | read |

These numbers look like Nordic's UART service, but they are shifted by one.
Here `6e400002` is the service.

A message is a little-endian u16 length, a command byte and data. Messages
over 20 bytes go out in 20-byte writes, 70 ms apart, and the last write is
filled with zeros.

| Bytes | Reads |
|-------|-------|
| `01 00 02` | Clock and time zone |
| `01 00 06` | Configuration |
| `01 00 12` | Activity, one sample a minute |
| `01 00 0d` | Light, one sample every 3 minutes |
| `01 00 0e` | Temperature, one sample every 10 minutes |

A history answer is the length, a u32 little-endian start time in local
seconds, then one byte per sample. `ff` is a missing activity or light
sample, and `7f` a missing temperature.

!!! warning "The erase command"
    The vendor app sends `02 00 10 01` after every sync, which erases the
    stored history. Keep a checked copy of all three histories before you
    send it. Reading does not need it.

See `device-specs/devices/tractive-motion.yaml` for the full
machine-readable spec.

## How sure are we?

- **From code, never tried**: everything except the manual's button steps.
  The app's encoder and decoder are clear, but no tag has been connected.
- **Probably**: the tag advertises the `6e400002` service, and temperature is
  in degrees C.
- **Easy to get wrong**: the app also holds a second protocol with service
  `69af0002-f994-3a57-749b-0e0aad3fca18`. Earlier notes took it for this
  tag's. The app uses it for a different, later tracker.
- **Unknown**: pairing, the name, the activity unit and the unit of light and temperature.

## References

- [Tractive MOTION user manual 1.3 (PDF)](https://i00.eu/file/403/5632-tractive-motion-manual.pdf)
- [PCMag review (2017)](https://www.pcmag.com/reviews/tractive-motion)
