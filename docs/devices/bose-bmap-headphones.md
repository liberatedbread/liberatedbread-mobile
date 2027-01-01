# Bose headphones and SoundLink speakers

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic
> **Manufacturer**: Bose
> **Manufacturer Status**: Active

## Overview

Bose headphones, earbuds and portable speakers that use the Bose Connect or Bose app. They share one message format over Bluetooth Classic serial, and newer ones also over Bluetooth LE.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Confidence | medium |

1. Pair in the phone's Bluetooth settings.
2. Open the serial port service.
3. Send 00 01 01 00 first.

Pair once in the phone's Bluetooth settings.

## Pairing

Ordinary Bluetooth pairing.

## Protocol Summary

| Byte | Meaning |
|---|---|
| 0 | Block: 0 product, 1 settings, 2 status |
| 1 | Function |
| 2 | Low four bits are the operator: 1 get, 2 set, 3 status, 4 error |
| 3 | Payload length |
| 4… | Payload |

| Send | Use |
|---|---|
| `02 02 01 00` | Battery |
| `01 06 01 00` | Noise cancelling mode |
| `01 06 02 01 01` | Noise cancelling high |
| `01 02 01 00` | Name |
| `00 05 01 00` | Firmware |

## How sure are we?

- **From both apps and open projects:** the frame, the blocks and the battery and noise cancelling commands.
- **Model differences:** a function that a model lacks answers with an error. Newer models use other noise cancelling functions.
- **Bluetooth LE, from the app only:** `d417c028-…` takes messages without pairing and `c65b8f2f-…` after pairing. Each write and notification has one extra byte in front, which is `00` for a short message.

See `device-specs/devices/bose-bmap-headphones.yaml` for the full spec.
