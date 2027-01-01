# Recon Instruments Snow2

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic
> **Manufacturer**: Recon Instruments (Intel)
> **Manufacturer Status**: Shutdown

## Overview

A small display for ski goggles. It runs Android 4.1. Recon stopped in 2017.

This spec lets a client recognise the display, and describes its trip files. Controlling it over
Bluetooth is not known.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: pair from the menu |
| Method | `bt_classic_pairing` |
| Confidence | low (not tried here) |

1. On the display open Settings, Smartphone Connection, and choose Android or iPhone.
2. Pair from the phone.

## Pairing

Factory Reset, under Settings, Advanced, erases trips, settings and added apps.

## Protocol Summary

Three vendor serial services: `b29e4260`, `b29e4261` and `b29e4262`, each followed by
`-9d8a-11e2-9e96-0800200c9a66`.

Trip files end in `.RIB`. Skip 14 bytes, then read 32-byte records and ignore the first one. Each
has the time, position, speed, height and temperature. The spec has the layout.

## How sure are we?

- **Good:** the trip file layout. It comes from a working open-source converter.
- **From the app only:** the three service UUIDs.
- **A guess:** which service does what, and whether the display lists them in a scan.

See `device-specs/devices/recon-snow2-hud.yaml` for the full spec.
