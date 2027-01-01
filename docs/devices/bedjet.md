# BedJet 3 and V2

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: BedJet
> **Manufacturer Status**: Active

## Overview

A fan and heater that blows warm or cool air under the bed covers. The BedJet 3 speaks Bluetooth
Low Energy. The older V2 uses a Bluetooth Classic serial port and its own frames.

**This blows heated air at a sleeping person.** Keep Off within one tap, and do not start heat for anyone who cannot feel it or move away.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| BedJet 3 name | `BEDJET_V3` |
| V2 name | `BEDJET` (Bluetooth Classic) |
| Confidence | medium (not tried by this project) |

Close the vendor app first: the BedJet 3 takes one connection at a time. Wi-Fi is only for the
vendor cloud and updates, and its password is sent over Bluetooth as plain text.

## Pairing

None for the BedJet 3. Anyone in range can connect and start the heater. The app bonds with a V2
before it opens the serial port.

## Protocol Summary

BedJet 3 service `00001000-bed0-0080-aa55-4265644a6574`.

| Characteristic | Use |
|---|---|
| `00002000-bed0-0080-aa55-4265644a6574` | Status, read and notify |
| `00002004-bed0-0080-aa55-4265644a6574` | Commands |
| `00002005-bed0-0080-aa55-4265644a6574` | Stored names and versions |

| Write | Meaning |
|---|---|
| `01 01` | Off |
| `01 02`, `01 05` | Cool, dry |
| `01 03`, `01 04`, `01 06` | Heat, turbo, extended heat |
| `03 tt` | Target, half degrees Celsius |
| `07 ss` | Fan, 5 + 5 × step percent |
| `02 hh mm` | Time remaining |

A notification starts with one extra byte. If it is not 0, read the same characteristic and add
what you get to the end. The packet ends in a checksum: the sum of all earlier bytes with every
bit flipped.

V2 frames are `58`, length, command, arguments and the same checksum.

See `device-specs/devices/bedjet.yaml` for the full spec.

## How sure are we?

The BedJet 3 part is solid: the vendor's app and an independent ESPHome client agree. The V2 part
comes only from the app. Nothing here was tried on a BedJet
by this project.

The V2 bootloader path (frames starting `42`) that erases and writes firmware is documented as
advanced: an interrupted or wrong image can brick the unit, so keep a known-good image and a recovery
path ready. The erase and write frames are not described here.

## References

- [ESPHome BedJet climate component](https://esphome.io/components/climate/bedjet/)
- [ha-bedjet, a Home Assistant integration](https://github.com/natekspencer/ha-bedjet)
- [BedJet support](https://bedjet.com/pages/support-center)
