# Phomemo Label Printers (M110, M120, M200, D30)

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (serial)
> **Manufacturer**: Zhuhai Quin Technology
> **Manufacturer Status**: Active

## Overview

Small thermal label printers. They take short commands and a bitmap over a Bluetooth serial
link.

Machine-readable spec: `device-specs/devices/phomemo-label-printers.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Model | Name in a scan starts with | Bytes per line |
|-------|----------------------------|----------------|
| M110 | `M002`, `Q002` | 48 |
| M120 | `Q009` | 48 |
| M200 | `M006`, `Q006`, `Q017` | 72 |
| D30 | `D30` | 12 |

All print 8 dots per mm. The M210, M3, M8, D68 and D80 use other commands that we have not
described.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Switch on and connect |
| Confidence | medium |

**Factory reset**: the M120 has a reset hole. Its manual does not say what it does.

**Rebinding to a new network**: does not apply. The printer uses no network.

## Pairing

The app asks for no password of its own. We do not know if the phone shows a pairing
question.

## Protocol

| Command | Bytes | Answer |
|---------|-------|--------|
| Battery | `1f 11 08` | `1a 04` and percent |
| Paper | `1f 11 11` | `1a 06`, `88` is none |
| Cover | `1f 11 12` | `1a 05`, `98` closed, `99` open |
| Firmware version | `1f 11 07` | `1a 07` and three numbers |
| Paper without gaps, with gaps, with black marks | `1f 11 0b`, `0a`, `26` | |
| Print a picture | `1b 40`, `1d 76 30 00`, size, bits | `1a 0f 0c` when done |

The spec has the picture layout, copies, margins and a worked example.

## How sure are we?

**Well supported**: the commands are readable in the maker's own M110 app, and the current
app has the same family.

**Maybe**:

- The limits for speed are guesses. Start low. The app offers a density up to 15.
- The switch-off time is a number from a list. The list of the D30 is not the list of the other models.
- Bluetooth LE probably takes the same data on characteristic `ff02`. Many other label
  printers use that number too.
- The names are short. Ask the owner which printer it is before you send anything.

We have not tried a printer.
