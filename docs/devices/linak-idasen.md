# IKEA IDÅSEN and LINAK Bluetooth Desks

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: LINAK
> **Manufacturer Status**: Active

## Overview

Sit-stand desks with a LINAK control box and a Bluetooth panel. IKEA sells one as IDÅSEN.

Heights on the wire are measured from the lowest position. Add about 620 mm for an IDÅSEN.

!!! warning "A moving desk can crush"
    Move it only when someone can see it, and keep Stop within reach.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, only pairing |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

1. Hold the Bluetooth button on the panel for 2 to 3 seconds, until it flashes blue.
2. Pair in the operating system.
3. Connect and read the height.

## Pairing

Ordinary Bluetooth bonding. The panel remembers eight devices. Hold the button for 10 seconds
to delete them all.

## Protocol Summary

All UUIDs are `99faXXXX-338a-1024-8a49-009c0215f78a`.

| Where | What |
|---|---|
| `0002` | Write `47 00` up, `46 00` down, `ff 00` stop, `fe 00` wake |
| `0021` | Height (16 bits, 0.1 mm) and speed (signed 16 bits, 0.01 mm/s), low byte first |
| `0031` | Target height, 16 bits, 0.1 mm, low byte first |
| `0011` | Messages to the panel, such as the base height |

One up or down command moves the desk for about a second. To reach a height, send wake and stop,
then the target every 0.4 seconds until the speed is 0. For 800 mm on a 620 mm base, that is
`08 07`.

## Other LINAK products

Beds and recliners from LINAK use the same Bluetooth service with other codes. See
[LINAK beds](linak-bed-control.md). The spec also lists the numbers for Wi-Fi setup, timers and more motor
groups, read from LINAK's apps. Their contents are mostly unknown.

## How sure are we?

- **Good:** moving, stopping and reading the height of an IDÅSEN. Many people use the client this
  comes from.
- **Maybe:** how to recognise the desk. LINAK's manual says `DESK` and four digits. Whether the
  service is advertised is a guess.
- **Less sure:** LINAK panels other than IKEA's.

See `device-specs/devices/linak-idasen.yaml` for the full spec.
