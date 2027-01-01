# Nyan BT Image Controller (NYAN GEAR)

> **Status**: Complete
> **Protocol**: BLE
> **Manufacturer**: NYAN GEAR / LOY SPACE / popled.cn
> **Manufacturer Status**: Active

## Overview

BLE-only white-label reskin of the [LOY SPACE protocol](autobaba-led-backpack.md). Identical packet format, commands, and backend API. NYAN GEAR sells the LED Backpack (V1 and V2), the LED Leg Bag and the LED Helmet Mount, and describes its backpack as Bluetooth only. Two apps are on record: NYAN GEAR (com.nyan.gear) and LOY SPACE (com.yskd.loywf), which NYAN's own store also points to.

See [AUTOBABA LED Backpack](autobaba-led-backpack.md) for the full protocol specification.

## Hardware

| Property | Value |
|----------|-------|
| Display | Full-color LED matrix: 64x64 (backpack), 16x16 (leg bag); helmet mount not known |
| Chipset | Unknown |
| Radio | BLE |
| FCC ID | Unknown |

## Protocol Summary

### BLE Services

| UUID | Name |
|------|------|
| `0000fff0-0000-1000-8000-00805f9b34fb` | LOY SPACE BLE Service |

### Characteristics

| UUID | Name | Properties | Purpose |
|------|------|------------|---------|
| `0000fff1-0000-1000-8000-00805f9b34fb` | Notify | Notify | Device acknowledgements |
| `0000fff2-0000-1000-8000-00805f9b34fb` | Write | Write without response | Commands and image data |

### Packet Format, Commands, and Image Upload

Identical to [AUTOBABA LED Backpack](autobaba-led-backpack.md). Same 0xAA55 header and binary commands; images go as GIF, not BMP, in chunks that are each acknowledged. Subscribe to FFF1, then wait about 300 ms before the first command. A BLE write starts with the AA55 frame itself, with no length in front. Power-on is `aa 55 ff ff 0a 00 03 00 c1 02 04 02 00 01 d4 03`. Captures of the official LOY SPACE app and the measured AUTOBABA backpack both show this; one public client puts a u16-LE length in front, and this page used to follow it. This project has measured no NYAN bag, but a public third-party project, stared/nyan-led-skills, reports a NYAN GEAR backpack accepting and answering bare frames at 64x64. Fixed brightness is 1–15, with zero mapped to 15; this variant is source-derived and not independently capture-verified.

The spec also carries the packets for the clock, rotation, playing a stored program, drawing on the live canvas and the optional panel password. All of them are reported from the app or from other panels, not tried on a NYAN bag by this project.

## Tools Used

- [x] APK decompilation (jadx)
- [ ] HCI snoop capture (pending)

## References

- [Google Play: NYAN GEAR](https://play.google.com/store/apps/details?id=com.nyan.gear)

## Contributors

- APK static analysis (jadx decompilation)
