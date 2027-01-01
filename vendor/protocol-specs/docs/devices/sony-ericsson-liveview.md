# Sony Ericsson LiveView (MN800)

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (serial port)
> **Manufacturer**: Sony Ericsson
> **Manufacturer Status**: Unsupported

## Overview

A small square remote display from 2010, worn on a strap or clip. It shows what the phone sends
and reports presses at its edges. It needs no account.
[Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) supports it.

Machine-readable spec: `device-specs/devices/sony-ericsson-liveview.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, pair once |
| Method | `bt_classic_pairing` |
| Passphrase protection | not_applicable (no network) |
| Confidence | high (vendor guide; not replayed) |

1. Turn the LiveView off. Hold the power button until the light flashes red and green.
2. Choose **LiveView** on the phone. If it asks for a code, enter `0000`.

If pairing fails the LiveView switches off. Start again.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes, code `0000` |
| Bonding | `required` |
| Unpairing | Pairing another phone replaces the old one |

## Protocol Summary

Serial port `00001101-0000-1000-8000-00805f9b34fb`. A message is its number, `04`, the data
length (4 bytes, big-endian) and the data. Answer a message that the watch starts with `2C` and
the number of that message.

| Message | Use |
|---------|-----|
| `01` | Ask for screen sizes and version. Send it first |
| `07` | Screen status from the watch. Answer with `08 00` |
| `26` | The watch asks for the time. Answer with `27` |
| `2A` | Vibrate: delay and length in ms |
| `05` | Show a panel of text |
| `13` | Show a picture |
| `17` | Number of menu items. 0 starts free drawing |
| `28` | Flash the light: colour (RGB565), delay and length in ms |
| `40` | Brightness: 96 off, 98 dim, 100 on, 101 automatic |
| `1D` | A press from the watch |

## How sure are we?

**Well supported** (two open clients and the vendor app agree): pairing, framing, message
numbers, time, vibration and presses.

**From the vendor app**: the light, brightness, clearing the screen, panels, menu items and alerts.

**Maybe:** the message that reads the brightness. No client uses it.

**Not known:** how firmware is updated.

## References

- [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge)
- [iLiveView](https://github.com/AriX/iLiveView)
- [LiveView user guide](https://www-support-downloads.sonymobile.com/mn800/userguide_EN_MN800_3.pdf)
