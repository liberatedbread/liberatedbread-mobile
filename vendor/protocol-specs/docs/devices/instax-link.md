# Fujifilm instax Link printers and mini LiPlay

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Fujifilm
> **Manufacturer Status**: Active

## Overview

Small Bluetooth printers that put a phone picture on instant film. This page covers the
mini Link family, the Link WIDE and the printer side of the mini LiPlay camera. You can read
how many prints are left, the battery and the model, and send a JPEG to print.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset** (not tried here):

1. Press the small Reset button on the printer.

The guide offers it when the printer does not work properly. It may be only a restart.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The app checks that the phone is paired with some models before it goes on. Whether the printer itself insists on pairing is not known.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `70954782-2d83-473d-9e5f-81e1d02d5273` | Printer | service |
| `70954783-2d83-473d-9e5f-81e1d02d5273` | Requests | write without response |
| `70954784-2d83-473d-9e5f-81e1d02d5273` | Answers | notify |

### Frame

`41 62`, length (2 bytes, high byte first, whole frame), command (2 bytes), data, checksum.
The checksum is 255 minus the low byte of the sum of everything before it.

| Command | Meaning |
|---|---|
| `00 01` | Maker, model, serial, firmware |
| `00 02` | Picture size, battery, film, print count |
| `10 00` to `10 03` | Send a picture |
| `10 80` | Print it |
| `30 00` | Tilt |
| `30 01` | LED |

Ask the printer for its picture size first. It differs between models.

See `device-specs/devices/instax-link.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, both characteristics, the frame and the checksum (three vendor apps agree)
- **Well supported**: the command numbers and the reply layouts
- **Maybe**: the image size and JPEG limit per model: ask the printer with read_image_info instead of trusting a table
- **Maybe**: which model answers which command; the LED and motion commands may not exist everywhere
- **Maybe**: the axis numbers have no known unit
- **Also**: the vendor app talks to the Link WIDE over Bluetooth Classic (serial
  port), with the same frames. That side has `ANDROID` in its name. The Bluetooth
  Low Energy side has `IOS` or `BLE`.
- **Unknown**: Whether the printer needs a pause between frames.
- **Unknown**: Which models have the LED and motion commands.
- **Not tested**: none of this was run on a device by this project.

## References

- [javl/InstaxBLE](https://github.com/javl/InstaxBLE)
- [instax mini Link 3 user guide](https://www.instax.com/mini_link_3/assets/pdf/manual_naen_202408.pdf)
- [instax Link WIDE user guide](https://www.instax.com/link_wide/common/pdf/LinkWIDE_Full_NAEN.pdf)
