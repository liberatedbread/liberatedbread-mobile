# Epson LabelWorks LW-600P

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (RFCOMM, SPP)
> **Manufacturer**: Epson
> **Manufacturer Status**: Unsupported (the iLabel app has left the Play Store)

## Overview

A label printer for 4 to 24 mm tape. USB and Bluetooth carry the same commands. The spec
covers status, feeding, cutting and printing. Keep fingers away from the cutter.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, ordinary pairing |
| Method | `bt_classic_pairing` |
| Confidence | medium (from open-source drivers, not tried) |

Pair with `LW-600P` and open the serial port, channel 1. One client can connect at a time.

## Pairing

Needed. The drivers report no PIN. An independent iPhone app cannot connect, because iOS does
not offer RFCOMM.

## Protocol Summary

A command is `1b 7b`, a length (parameters + 3), a letter, its parameters, the low byte of the
sum of letter and parameters, and `7d`.

| Command | Bytes |
|---|---|
| Status | `1b 7b 05 51 05 00 56 7d` |
| Feed | `1b 7b 04 2b 00 2b 7d` |
| Feed and cut | `1b 7b 04 2b 01 2c 7d` |
| Cancel, or end a job | `1b 7b 03 40 40 7d` |

The status reply is 64 bytes of text, such as `ST:00;ER:00;`, with the tape width in `TW`.
Labels are sent as columns of dots at 180 dots per inch, right-hand column first.

See `device-specs/devices/epson-labelworks-lw600p.yaml` for the full spec.
