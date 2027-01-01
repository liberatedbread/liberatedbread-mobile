# Technics EAH earbuds and headphones

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic and BLE
> **Manufacturer**: Panasonic (Technics)
> **Manufacturer Status**: Active

## Overview

Technics earbuds and headphones carry their settings in a frame format made by Airoha,
the chip maker. The spec gives the connection, the frame and the main commands: noise
control, sound settings, multipoint, batteries and find.

Machine-readable spec: `device-specs/devices/technics-audio.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | not_applicable |
| Confidence | medium |

1. Put the earbuds into pairing as their manual says.
2. Choose the name with EAH- in the Bluetooth settings.
3. Open RFCOMM to 00000000-0000-0000-0099-aabbccddeeff.

If asked for a passkey, enter 0000. Factory reset differs by model: the steps for the
A800, AZ40, AZ60 and AZ100 are in the spec.

## How sure are we?

- **Well supported:** the UUIDs and the frame, from the app.
- **Reported:** the command numbers. They are in the app, and another project ran the main
  ones on an AZ100.
- **LE service:** the app uses it only for the AZ80, AZ60M2, AZ40M2 and AZ100, and only
  while they are connected by LE Audio.
- **Not known:** which commands the older models accept.

## References

- [technics-az100-controller](https://github.com/V1ck3s/technics-az100-controller): Open
  client for the EAH-AZ100.
