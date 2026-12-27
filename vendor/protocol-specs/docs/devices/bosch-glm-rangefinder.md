# Bosch GLM Laser Distance Meters

> **Status**: Spec Available
> **Protocol**: BLE (older models: Bluetooth Classic)
> **Manufacturer**: Bosch
> **Manufacturer Status**: Active

## Overview

Press the button on the meter and the distance arrives over Bluetooth, in metres.
The facts come from two open clients. This project has not tried them on a meter.

Machine-readable spec: `device-specs/devices/bosch-glm-rangefinder.yaml`. Where
this page and the spec disagree, the spec wins.

## Which model do you have?

| Model | Link | Covered |
|-------|------|---------|
| GLM 50-27 CG | BLE | Yes |
| Other BLE models (GLM 100-25 C, 120 C, 150 C, 400 C and more) | BLE | Not established; may use the same frames |
| GLM 100 C, first GLM 50 C | Bluetooth Classic | Bytes are in the spec, but a client must open the serial link |
| EXLM100-39CG and similar | BLE with its own pairing | No |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (open clients do it; not replayed) |

1. Turn on Bluetooth on the meter.
2. Look for the advertised service `02a6c0d0-0451-4000-b000-fb3210111989` and connect.
3. Subscribe to `02a6c0d1-…`, then write `c0 55 02 01 00 1a` to it.
4. Press the measure button.

## Readings

A reading starts `c0 55 10 06`. Bytes 7 to 10 are the distance in metres, as a
little-endian float. Ignore frames that start any other way.

## Checksum

Requests end in a CRC-8: polynomial `0xA6`, initial value `0xAA`, no reflection.
We worked this out from the requests the open clients send. It fits all six, on
BLE and Classic models alike.

## Not known yet

The measuring mode, angles, and how to start a measurement over BLE. See
`remaining_unknowns` in the spec.

## References

- [Bosch-GLM50C-Rangefinder](https://github.com/ketan/Bosch-GLM50C-Rangefinder) (BLE)
- [BOSCH-GLM-rangefinder](https://github.com/philipptrenz/BOSCH-GLM-rangefinder) (Bluetooth Classic)
- [ImageMeter's device table](https://www.imagemeter.com/manual/bluetooth/devices/)
