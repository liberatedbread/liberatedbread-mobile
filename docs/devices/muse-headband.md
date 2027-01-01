# Muse headbands

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: InteraXon
> **Manufacturer Status**: Active

!!! warning
    This is not a medical device. Do not use it to find or treat an illness.

## Overview

A headband that streams brain waves (EEG), movement and, on most models, pulse
sensor data. It needs no account; only the vendor app does.

This page covers the Muse 2016, Muse 2, Muse S and Muse S Athena. The first Muse
from 2014 uses Bluetooth Classic and is not covered.

## Setup and Pairing

No pairing. Close the Muse app and connect. Subscribe to the control
characteristic and the data you want. Then send `halt`, a preset and `start`,
waiting for each reply. Send `keep_alive` every few seconds.

## Protocol

Commands are text on `273e0001-4c4d-454d-96be-f03bac821358`: a length byte, the
text and a newline. The length counts the newline.

| Data | Characteristics | Layout |
|---|---|---|
| EEG | `273e0003` to `273e0006` | Counter, then twelve 12-bit samples |
| Movement | `273e0009`, `273e000a` | Counter, then three x, y, z sets |
| Battery | `273e000b` | Not on the Athena |
| Pulse | `273e000f` to `273e0011` | Counter, then six 24-bit samples |
| Everything | `273e0013` | Athena only |

An EEG sample of `800` is 0 µV. Skin contact is worked out by the app. The
headband does not send it.

## How sure are we?

**Well supported:** the channels, commands and scales for the Muse 2016, 2 and
S. Three open clients and the vendor app agree.

**Maybe:**

- The Athena. It has one open client, and the vendor app disagrees with it on two header fields.
- The sign of the gyroscope. The vendor app uses a minus sign, and open clients do not.
- The battery voltage scale on some models.
- What `L1` does on the Athena. Sources disagree.

**Not known:** the temperature and reference channels.

## References

- [muse-js](https://github.com/urish/muse-js)
- [MuseLSL2](https://github.com/DominiqueMakowski/MuseLSL2)
- [OpenMuse](https://github.com/DominiqueMakowski/OpenMuse)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/muse-headband.yaml)
