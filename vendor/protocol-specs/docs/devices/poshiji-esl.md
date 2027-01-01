# Poshiji PSJ E-Paper Tag

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Low Energy
> **Manufacturer**: Poshiji
> **Manufacturer Status**: Active

## Overview

Battery e-paper price tags with black, white, yellow and red. A client reads the model from
the advertisement, connects and sends one picture.

Machine-readable spec: `device-specs/devices/poshiji-esl.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Device number | Model | Screen |
|---------------|-------|--------|
| 153 | PSJ-420 | 400x300 |
| 140 | PSJ-213 | 250x122 |

Tags with device number 97, 102, 106, 109, 119 or 122 use another picture layout that
nobody has described. Do not send to them.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Insert batteries and connect |
| Confidence | medium |

**Factory reset**: none is documented. The tag keeps no owner.

**Rebinding to a new network**: does not apply. The tag uses no network.

## Pairing

None. Anyone in Bluetooth range can change the picture.

## Protocol

Every message starts with the letters `XTE`, a type, a length and a checksum, which is the
low byte of a sum.

1. Send the start command with the size of the picture.
2. Send the picture in blocks of up to 1211 bytes.
3. Send the finish command and wait for the answer.

The advertisement also gives the battery in percent and the firmware version. The spec has
the frame layouts, the picture format and two worked commands.

## How sure are we?

**Well supported**: a PSJ-420 owner checked the transfer with the open-source client.

**Maybe**:

- It is a single source.
- The PSJ-213 is listed, but we found no report that it was tried.
- The last byte of a longer advertisement may be the temperature.

## References

- [hass-ble-esl](https://github.com/eigger/hass-ble-esl)
