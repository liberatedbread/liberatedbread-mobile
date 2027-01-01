# eufy Ear Thermometer T9170

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: eufy (Anker Innovations)
> **Manufacturer Status**: Active

## Overview

A Bluetooth ear thermometer that sends one reading after each measurement.

!!! warning "Do not decide on treatment from a reading made with this spec"
    The layout was read from an app and never compared with the thermometer's own display. Trust the display.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Advertised name | `eufy T9170` |
| Service | `fff0`, a generic number |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

1. Turn on the thermometer.
2. Connect at once and subscribe to the notify characteristic. Expect: notifications while it measures.

**Factory reset**: No reset steps were found.

## Pairing

None was seen in the app.

## Protocol Summary

| First byte on `fff4` | Meaning |
|---|---|
| `ff` | Reading: counter, then the temperature u16, high byte first, tenths of a °C |
| `ee` | Error, with a code |
| `f0` | Turned off |

Write `fd 30` to `fff3` to turn it off.

See `device-specs/devices/eufy-t9170-thermometer.yaml` for every field.

## How sure are we?

Medium. It was read from an old version of the vendor's app, which treats the number as Celsius. Whether the unit switch on the device changes that is not known.

Still unknown:

- Whether the display unit changes the number.
- Whether stored readings can be read.

## References

No public page about this protocol was found. The facts come from the vendor's app.
