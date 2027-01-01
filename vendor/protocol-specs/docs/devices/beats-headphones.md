# Beats headphones and speakers

> **Status**: Spec Available (untested)
> **Protocol**: BLE + Bluetooth Classic (SPP)
> **Manufacturer**: Beats (Apple)
> **Manufacturer Status**: Active

## Overview

Headphones, earbuds and the Pill speaker. Newer models take settings over Bluetooth: noise
cancelling, transparency, ear detection and more. Models with the W1 chip use other messages that
are not mapped here.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Account | Not needed |
| First step | Pair as normal headphones |
| Confidence | medium (not tried by this project) |

Pair the product as you would for music. Then open the serial channel and ask for the product
number.

## Pairing

Normal headphone pairing. Hold the button on the product or case until the light flashes.

## Protocol Summary

Use the serial port profile, or GATT with service `78dfa50a-fca4-98b8-c24a-9d5e0b651547` and
characteristic `94110001-6d9b-4225-a4f1-6a4a7f01b0de`. On GATT put `01` in front of each frame.

| Part | Bytes |
|---|---|
| Start | `ff b2` |
| Length | 2, whole frame |
| Sequence | 1 |
| Code | 2 |
| Data | any |
| CRC-32 | 4 |

Numbers are low byte first. An answer has the code of the request plus 1, and a status byte
between the code and the data. To ask for the battery
level over serial, write `ff b2 0b 00 01 30 04 84 28 e5 06`. In the answer, the third data byte is
the percentage and the fourth is 1 when charging.

Code `015a` sets the listening mode. Its data is the mode (0 off, 1 noise cancelling, 2
transparency) and then `64`.

See `device-specs/devices/beats-headphones.yaml` for the full spec.

## How sure are we?

The frame, the CRC and the codes come from the maker's app. We expect the same codes over GATT,
but the app is only sure to use that path for firmware. The app reads two of the five battery
bytes; the others are not known. No product was tried.

## References

- [CAPod](https://github.com/d4rken-org/capod)
- [OpenPods](https://github.com/adolfintel/OpenPods)
- [LibrePods](https://github.com/librepods-org/librepods)
