# Garmin watches and trackers

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Garmin
> **Manufacturer Status**: Active

## Overview

This page tells the three generations of Garmin watch services apart and lists
their messages. **It is not enough to control a watch.** For that, see
[Gadgetbridge](https://gadgetbridge.org/gadgets/wearables/garmin/).

Bike radars use a different service. See [Garmin Varia](garmin-varia.md).

## Setup and Pairing

Put the watch in pairing mode from its menu. It either pairs with the phone in
the normal way or uses Garmin's own key exchange.

## Protocol

| Generation | Service |
|---|---|
| Current (Multi-Link) | `6a4e2800-667b-11e3-949a-0800200c9a66` |
| Older | `6a4e2401-667b-11e3-949a-0800200c9a66` |
| Oldest | `9b012401-bc30-ce9a-e111-0f67e491abde` |
| vívokí | `00001001-7791-11e2-9452-f23c91aec05e` |

Garmin bike radars also have `6a4e2800`, so it does not prove a watch.

To open a Multi-Link stream, send `00 00`, an 8-byte client ID, the stream number
and a flags byte. The answer gives a one-byte handle. Every later packet of that
stream starts with it.

Messages have a length, a number, data and a CRC-16/ARC. They are packed with
COBS, and numbers are low byte first. The spec lists about 50 message numbers. `5023` is battery and `5039` is find my phone.

Live values such as heart rate and Body Battery have their own characteristics,
`6a4e2501` to `6a4e250d`. Their layouts are not known.

## How sure are we?

No watch was used. Everything comes from the vendor app.

**Well supported:** the service numbers, the message numbers, the frames, how a
stream is opened and the order of the key exchange.

**Maybe:**

- Which services a watch advertises. The app looks for them only after it connects.
- What each characteristic allows.

**Not known:** the reliable Multi-Link mode, the live values' layouts and one step
of the key exchange.

## References

- [Gadgetbridge: Garmin](https://gadgetbridge.org/gadgets/wearables/garmin/)
- [FIT file format](https://developer.garmin.com/fit/overview/)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/garmin-wearables.yaml)
