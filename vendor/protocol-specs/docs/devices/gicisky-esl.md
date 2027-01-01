# Gicisky / PickSmart Bluetooth E-Paper Tag

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Low Energy
> **Manufacturer**: PickSmart (Gicisky)
> **Manufacturer Status**: Active

## Overview

Battery e-paper price tags from 2.1 to 10.2 inches, sold under many names. A client reads
the size and colours from the advertisement, connects, and sends one picture.

Machine-readable spec: `device-specs/devices/gicisky-esl.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

The advertisement carries a type number that gives the size and colours.

| Type | Screen | Colours |
|------|--------|---------|
| `0x000b` | 2.1 inch, 212x104 | black, white, red |
| `0x00a0` | 2.1 inch, 250x132 | black, white (one source says also red) |
| `0x010b` | 2.13 inch, 250x122 | black, white, red |
| `0x0028` / `0x0033` / `0x002e` | 2.9 inch, 296x128 | two / with red / with red and yellow |
| `0x022b` | 3.7 inch, 240x416 | black, white, red |
| `0x004b` / `0x004e` | 4.2 inch, 400x300 | with red / with red and yellow |
| `0x012b` | 7.5 inch, 800x480 | black, white, red |
| `0x008b` | 10.2 inch, 960x640 | black, white, red |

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

The service is `fef0`. Commands and answers use `fef1`, picture data uses `fef2`.

1. Write `01`. The answer gives the packet size, usually 244.
2. Write `02` and the picture length.
3. Write `03`. The tag answers `05`, a status and the packet it wants.
4. Write that packet to `fef2`: its number, then up to 240 bytes. Repeat until the status
   is 8.

The spec has the three picture formats, the rotation for each model and the battery byte.

### Wi-Fi frames

PickSmart also sells Wi-Fi picture frames (PW73-E6, PW75R, PW102R, PW133R). They are set up
over their own network `PW001`, then get pictures from PickSmart's cloud. No local way to
send a picture is known.

## How sure are we?

**Well supported**: four independent open-source clients use the same transfer, and their
authors used real tags.

**Maybe**:

- What each bit of the type number means. PickSmart's own tables disagree, so use the list.
- Other service numbers (`fbf0`, `fcf0`, `fdf0`) are in the vendor app and probably work
  the same way.
- Three extra commands in one client, for the address and settings, are not explained.

We have not tried a tag ourselves.

## References

- [gicisky-tag](https://github.com/fpoli/gicisky-tag)
- [hass-ble-esl](https://github.com/eigger/hass-ble-esl)
- [OpenEPaperLink](https://github.com/OpenEPaperLink/OpenEPaperLink)
- [ATC_GICISKY_ESL](https://github.com/atc1441/ATC_GICISKY_ESL), replacement firmware
