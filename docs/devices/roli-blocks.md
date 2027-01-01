# ROLI Blocks

> **Status**: Spec Available (untested)
> **Protocol**: BLE-MIDI / USB MIDI
> **Manufacturer**: ROLI (now Luminary ROLI)
> **Manufacturer Status**: Active

## Overview

Music blocks that snap together. Playing notes is [standard Bluetooth MIDI](ble-midi.md) or USB MIDI and needs nothing special. This page adds ROLI's own messages, which report joined Blocks, touches, buttons and settings, and can draw on a Lightpad. No account is needed.

The machine-readable spec is `device-specs/devices/roli-blocks.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Models | Lightpad, Lightpad M, Seaboard, Live, Loop, Touch, Developer Control |
| USB | Vendor `2af4`; Lightpad `0900`, Seaboard Block `0700` |
| Bluetooth name | `Seaboard Block XXXX` |
| Not covered | Seaboard RISE, LUMI Keys, Piano M, Airwave |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. Press the power button. Its right light turns light blue.
2. Connect from a MIDI app, not from the normal Bluetooth settings. The light turns dark blue.

**Factory reset:** No button reset was found. The protocol has a factory reset message, listed under protocol_details.destructive. Nobody here has sent it.

**Rebinding:** Press the power button and connect again.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | unknown |
| Security mode | `unknown` |
| Bonding | unknown |
| Confidence | low |

A MIDI connection, not a normal Bluetooth pairing. Whether the Block asks for a bond is not known.

## Protocol Summary

```
f0 00 21 10 77 | index | packed data | checksum | f7
```

The data is a run of fields of any bit width, lowest bit first, cut into 7-bit
bytes. The checksum starts at the number of packed bytes; for each byte it
becomes `3 x c + byte`; the low 7 bits are sent.

| Message | Meaning |
|---------|---------|
| `f0 00 21 10 78 3f f7` | Ask for the serial number |
| `f0 00 21 10 77 00 01 01 00 5d f7` | Ask which Blocks are joined |
| `f0 00 21 10 77 00 01 02 00 60 f7` | End API mode |
| `f0 00 21 10 77 00 01 00 00 5a f7` | Begin API mode |
| `f0 00 21 10 77 00 01 03 00 63 f7` | Ping, every 400 ms |

Messages that reset a Block, save a program or write firmware are listed in the
spec as a warning. They are not offered as commands.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Message numbers, widths, packing and checksum, from ROLI's own open code.
- Lights on a Lightpad Block M over USB, reported by blocksd.

**Maybe**

- That ROLI's messages work over Bluetooth. Our sources only show the MIDI layer.
- The Bluetooth name of the Lightpad.
- That the Bluetooth address starts 48:B6:20.

**Not known**

- Whether ROLI's messages work over Bluetooth, and on which Blocks.
- The Bluetooth names of Blocks other than the Seaboard Block.
- Whether a Block asks for a bond.
- The scale of the battery level.
- Where a copy of the official firmware files can be found.

## References

- [JUCE Blocks module](https://github.com/juce-framework/JUCE/tree/6bb3b9208b1fa3cb12d35951c607163bf609c197/modules/juce_blocks_basics)
- [BLOCKS-SDK](https://github.com/WeAreROLI/BLOCKS-SDK)
- [Connecting Blocks](https://weareroli.github.io/BLOCKS-SDK/connecting_blocks.html)
- [blocksd](https://github.com/hyperb1iss/blocksd)
- [Seaboard Block M manual](https://m.media-amazon.com/images/I/A1MzLVq7WCL.pdf)
