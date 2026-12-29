# Zebra ZQ500 Series Mobile Printers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Zebra Technologies
> **Manufacturer Status**: Active

## Overview

Belt printers for labels and receipts (ZQ510, ZQ511, ZQ520, ZQ521). One Bluetooth LE service
carries the same ZPL or CPCL text as the serial port. It is slow, so Zebra advises Classic
Bluetooth for big jobs. The spec is identify-only.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (Zebra's documentation, not tried) |

The Bluetooth name is the printer's serial number, so the user has to pick it. Zebra's note
covers the ZQ510 and ZQ520 and says later printers work the same way.

## Pairing

None by default. An owner can require it.

## Protocol Summary

Service `38eb4a80-c570-11e3-9507-0002a5d5c51b`:

| Characteristic | Use |
|---|---|
| `38eb4a81` | From the printer. Turn on indications first |
| `38eb4a82` | To the printer |

Write `~HI` for the model and firmware, `~HS` for status, or a whole ZPL label to print it.

See `device-specs/devices/zebra-zq5-mobile-printers.yaml` for the full spec.
