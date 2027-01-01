# Zhsunyco WOLINK E-Paper Tag

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Low Energy
> **Manufacturer**: Zhsunyco
> **Manufacturer Status**: Active

## Overview

Battery e-paper price tags from Zhsunyco. A client reads the model from the advertisement,
answers a challenge, and sends one compressed picture. Zhsunyco also sells
[easyTag](zhsunyco-easytag-esl.md), which works differently.

Machine-readable spec: `device-specs/devices/zhsunyco-wolink-esl.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Screen version | Size | Colours |
|----------------|------|---------|
| `0x0303` | 2.9 inch, 296x128 | black, white, red |
| `0x0201` | 3.5 inch, 384x184 | black, white, red, yellow |
| not known | 3.7 inch, 240x416 | black, white, red, yellow |

More sizes from 1.54 to 13.3 inches exist, but their screen version is not known.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Insert batteries and connect |
| Confidence | medium |

**Factory reset**: none is documented. The tag keeps no owner.

**Rebinding to a new network**: does not apply. The tag uses no network.

## Pairing

No Bluetooth pairing. The tag sends 16 bytes and wants them back encrypted with AES. The key
is the same on every tag and is public, so this does not keep anyone out.

## Protocol

1. Read the challenge, encrypt it, write it back. Nothing else may come first.
2. Compress the picture in blocks of 8192 bytes.
3. Write it in pieces: `00 a5`, the offset, the data.
4. Write `02 a5` and the size. Wait for the status byte `ff`.

The spec has the key, the block layout, the error numbers and a worked example.

## How sure are we?

**Well supported**: the client's authors used a 2.9 inch red tag and a 3.7 inch four-colour
tag.

**Maybe**:

- Everything comes from one project. Nobody has confirmed it separately.
- Other sizes are untested.
- For 13.3 inches the project gives two different sizes.

## References

- [hass-ble-esl](https://github.com/eigger/hass-ble-esl)
