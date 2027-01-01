# Polaroid Zip

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (SPP control, OBEX Object Push)
> **Manufacturer**: Polaroid (made by Zink)
> **Manufacturer Status**: Abandoned

## Overview

A pocket printer for 2 x 3 inch ZINK paper, model POLMP01. Its app is gone from Google Play.
The printer has two Bluetooth services: one for short commands, and one that takes the picture
as an ordinary Bluetooth file push.

Machine-readable spec: `device-specs/devices/polaroid-zip.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Name | `Polaroid ZIP(XX:XX)`. The manual shows `Pomini(XX:XX)` |
| Confidence | medium |

Turn the printer on and push a JPEG to it over Bluetooth. An open macOS app prints this way.

**Factory reset**: unknown.

## Pairing

Not needed from a Mac. The manual has phone users pair first. An iPhone app cannot reach
these services.

## Protocol Summary

**Printing** is a standard OBEX Object Push to service `1105`, channel 4 on a real unit:

1. Connect with `80 00 07 10 00 ff ff`.
2. Send the picture in 4 KB packets, at about 12 KB per second. Wait for `90 00 03` after each.
3. The last packet starts with `82`. The answer `a0 00 03` means that it prints.

Use a portrait baseline JPEG of 640 x 960 pixels and 45 KB or less. With bigger files sent
fast, parts of the picture go missing and no error comes back.

**Control commands** on the serial port are not needed for printing, and nobody has confirmed
them.

Each command is `1b 2a 43 41 00 00`, a two-byte number with the high byte first, and its data.
There is no length and no checksum.

| Number | Use | Data |
|--------|-----|------|
| `0000` | Announce a picture | size (3 bytes), copies, post mode, page 1, page 2, print mode, ratio |
| `0001` | Cancel | none |
| `0100` | Ask for details | none |
| `0101` | Change settings | auto exposure, auto power-off, print mode |
| `0200` | Start an action | data type |
| `0600` | Ask for state | none |

Numbers `0300`, `0301` and `0500` belong to firmware updates. They are described in the spec
and not offered as commands.

## How sure are we?

**Supported by one source**: printing, the name and the channels, from an open macOS app whose
author used a real printer.

**Maybe**:

- The control commands, from an earlier reading of the old app. That app is no longer on hand.
- The error codes, which come from a sibling printer by LG.

**Not known**: the reply layouts and most field values. Do not show a battery level from them.

## References

- [POLMP01 manual](https://fccid.io/2ADOC-POLMP01/User-Manual/User-Manual-3393440)
- [polaroid-zink-printer-driver](https://github.com/ethanpierce/polaroid-zink-printer-driver), an open macOS app with protocol notes
