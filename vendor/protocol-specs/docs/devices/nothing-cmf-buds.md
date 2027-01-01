# CMF Buds 2a

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic serial (RFCOMM), private service
> **Manufacturer**: Nothing Technology
> **Manufacturer Status**: Active

## Overview

Wireless earbuds from Nothing's CMF brand. Battery, noise control, bass and equaliser go
over a private serial service on the normal music connection. Other Nothing and CMF earbuds
use the same frame, but this spec was checked against the Buds 2a only.

The machine-readable spec is
[`nothing-cmf-buds.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/nothing-cmf-buds.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Service | `aeac4a03-dff5-498f-843a-34487cf133eb` |
| Bluetooth name | `CMF Buds 2a` |
| Manufacturer data | Company `0x0CCB`, with the model number and the Classic address |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Pair them as headphones. Then find the private service by SDP and open it. It was channel 6 once, but do not count on that.

**Factory reset:**

- *Case button*: Put both earbuds in the case and leave it open. Hold the button on the case for 10 seconds.

Clears the pairing. The article does not list what else.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `just_works` |
| Bonding | `required` |
| Confidence | Medium |

## Protocol Summary

`55`, control word, command, length, sequence, payload, CRC. Numbers are little-endian.

The CRC is CRC-16/MODBUS with a twist: in a command it covers the whole frame before it,
but in a reply it covers **only the payload**. An empty reply ends in `ff ff`.

| Action | Bytes |
|---|---|
| Read the batteries | `55 60 01 07 c0 00 00 17 2d 11` |
| Transparency on | `55 60 01 0f f0 03 00 1c 01 07 00 fc 1b` |

## How sure are we?

- **Confirmed in a public capture:** the frame, both CRC rules, the battery, and noise
  control for high, off and transparency. All 60 frames fit. It was an owner's capture, not ours.
- **From the app, not captured:** the command that sets a gesture.
- **Fuzzy:** the commands that set the equaliser and bass. They come from app
  code and Gadgetbridge. Some noise levels may not exist on this model.
- **Not known:** how the bass number maps to the level in the app.

The worked examples are checked by
[`test_nothing_cmf_buds_spec.py`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/tests/test_nothing_cmf_buds_spec.py).

## References

- [Gadgetbridge: Nothing earbuds](https://gadgetbridge.org/gadgets/headphones/nothing/). Open-source Android app with support for this family.
- [Gadgetbridge issue 6028](https://codeberg.org/Freeyourgadget/Gadgetbridge/issues/6028). Source of the capture.
- [debarkak/nothingx-pc](https://github.com/debarkak/nothingx-pc). Open-source desktop client.
- [oneydef/EarA-linux](https://github.com/oneydef/EarA-linux). Open-source Linux client.
- [How do I reset CMF earbuds?](https://support.nothing.tech/hc/en-us/articles/34007565918225-How-do-I-reset-CMF-earbuds). Nothing's reset steps.
- [Does CMF Buds 2a support dual connection?](https://support.nothing.tech/hc/en-us/articles/34007644198161-Does-CMF-Buds-2a-support-dual-connection). Two connections, one app.
