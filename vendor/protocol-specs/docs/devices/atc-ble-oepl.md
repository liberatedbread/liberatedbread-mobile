# ATC_BLE_OEPL E-Paper Tag Firmware

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Low Energy
> **Manufacturer**: OpenEPaperLink community (atc1441)
> **Manufacturer Status**: Active

## Overview

Free firmware for Bluetooth e-paper tags of several makes. It replaces the maker's firmware,
so the maker's app no longer works. A client asks the tag for its size and sends a picture.

Tags that keep the maker's firmware are in [Gicisky](gicisky-esl.md),
[WOLINK](zhsunyco-wolink-esl.md), [easyTag](zhsunyco-easytag-esl.md) and
[Poshiji](poshiji-esl.md). The Wi-Fi base station is [OpenEPaperLink](openepaperlink-ap.md).

Machine-readable spec: `device-specs/devices/atc-ble-oepl.yaml`. Where this page and the spec
disagree, the spec wins.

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

One characteristic, `1337`, takes commands and sends replies.

| Command | Bytes |
|---------|-------|
| Screen size and colours | `00 05` |
| All settings | `00 11` |
| Light on, light off | `00 01 03`, `00 01 00` |
| Announce a picture | `00 64` and 17 bytes |
| Finish, after the picture | `00 03` |

After the announcement the tag asks for the picture block by block. The spec has the steps,
the checksums and a worked example. The advertisement gives the battery voltage and, in the
newer layout, the temperature.

## How sure are we?

**Well supported**: the firmware's own community wrote the client.

**Maybe**:

- We read one version of the client and have not tried a tag.
- The client says `00 03` shows the picture. The firmware source says the tag draws by itself.

Thermometers with firmware by the same author also have names that start with `ATC_`. Check
the company number `0x1337` too.

## References

- [py-atc-ble-oepl](https://github.com/OpenDisplay-org/py-atc-ble-oepl)
- [OpenEPaperLink wiki](https://github.com/OpenEPaperLink/OpenEPaperLink/wiki)
