# Zhsunyco easyTag E-Paper Tag

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Low Energy
> **Manufacturer**: Zhsunyco
> **Manufacturer Status**: Active

## Overview

Battery e-paper price tags from Zhsunyco. A client sends a header and numbered packets, and
the tag answers with its battery voltage and temperature. Zhsunyco's other line,
[WOLINK](zhsunyco-wolink-esl.md), works differently.

Machine-readable spec: `device-specs/devices/zhsunyco-easytag-esl.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Model | Screen |
|-------|--------|
| ET0154-33B | 200x200 |
| ETR0213-36B, ETR0213-39B | 250x122 |
| ET0266-3A | 296x152 |
| ET0290-3DB, ETR290-FF | 296x128 |
| ET0350-55B | 384x184 |
| ET0420-40B, ET0420-43B | 400x300 |
| ETR0580-4FB | 648x480 |
| ET0750-44B | 800x480 |
| ET1020-64 | 960x640 |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Insert batteries and connect |
| Confidence | low |

**Factory reset**: none is documented. The tag keeps no owner.

**Rebinding to a new network**: does not apply. The tag uses no network.

## Pairing

None. The data is only scrambled with a byte made from the tag's address.

## Protocol

1. Connect and subscribe to `00001526-…`.
2. Write a 20-byte header to `00001525-…` with the size, the packet count and a CRC.
3. Write the packets. Each has a number, 200 bytes and a CRC.
4. Read the answer: battery in 0.1 V and temperature in °C.

Every byte is XORed with one key byte. The spec has the key table, the CRC, the picture
format and a worked header.

## How sure are we?

**Not very.** One open-source client has this protocol, and its authors say they never
tried it on a real tag. We have not either.

The service number comes from a Nordic sample program, so other gadgets use it. Check that
the name starts with `easyTag` before you send anything.

## References

- [hass-ble-esl](https://github.com/eigger/hass-ble-esl)
