# Zero electric motorcycles

> **Status**: Identify-only (untested)
> **Protocol**: BLE and Bluetooth Classic (SPP)
> **Manufacturer**: Zero Motorcycles
> **Manufacturer Status**: Active

## Overview

Electric motorcycles that report charge level, charging and motor data to a phone. Only reading is described here.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Park the motorcycle, switch it on, and pair from the dash. 2014 models: hold MODE for 5 seconds. 2024 models: Preferences, then Bluetooth Pairing.

## Pairing

The motorcycle has to be put into pairing mode each time you add a phone.

## Protocol Summary

Newer models offer a serial port over Bluetooth LE (service `fefb`). Older ones use Bluetooth
Classic. A packet on a newer model is:

`f1 f2 f4 f8 | length | tag | sequence | body | CRC-32 | f8 f4 f2 f1`

The length counts groups of four bytes. Send a tag with an empty body to ask for that data. Tag
3 answers with the motorcycle's information; byte 55 of the body is the charge level in percent.
That packet also holds the frame number and a passcode, so keep it private.

## How sure are we?

- **Good:** The serial services and the packet layout. Both the sending and the receiving code were read.
- **Good:** The pairing steps, from the manuals.
- **Maybe:** Motor controller data: the app reads it in a different byte order from the rest.
- **Maybe:** Charging time is probably in minutes.
- **Maybe:** The order of the four-letter tags on older models.
- **Not known:** Byte order and units of the motor controller data.
- **Not known:** Which order the four-letter tags have on the wire.
- **Not known:** Bodies of most packets.
- **Not known:** How to remove a paired phone.

See `device-specs/devices/zero-motorcycles.yaml` for the full spec.
