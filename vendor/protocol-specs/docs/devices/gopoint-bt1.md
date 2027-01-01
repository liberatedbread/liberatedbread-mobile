# GoPoint BT1 OBD-II Adapter

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (serial port)
> **Manufacturer**: GoPoint Technology
> **Manufacturer Status**: Unsupported

## Overview

A plug for a car's OBD-II socket. It is **not** ELM327-compatible, so ordinary OBD apps do not
work with it. Its own protocol has not been published or worked out.

!!! warning "In a car"
    Do not experiment while driving. Unknown bytes could clear fault codes or disturb the car.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: pairing |
| Method | `bt_classic_pairing` |
| Confidence | low (not tried here) |

1. Plug it into the car.
2. Press the pairing button and pair in the Bluetooth settings.

## Pairing

No PIN is documented. Do not assume `0000` or `1234`.

## Protocol Summary

The standard serial port, `00001101-0000-1000-8000-00805f9b34fb`, on Android and PCs. iPhones use
Apple's accessory route. What goes over it is not known.

Do not send AT commands or plain OBD requests to it.

## How sure are we?

- **Good:** that it uses the serial port and is not ELM327. The app and two other projects agree.
- **Not known:** the protocol, the Bluetooth name, and whether the BT1A is the same.

See `device-specs/devices/gopoint-bt1.yaml` for the full spec.
