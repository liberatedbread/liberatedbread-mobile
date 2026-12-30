# OpenBCI Ganglion

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: OpenBCI
> **Manufacturer Status**: Active

## Overview

A four-channel research board for EEG, EMG and ECG signals, 200 samples a second.

It is not a medical device. Run it from batteries only while anyone is wired to it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from OpenBCI's documents and open-source clients, not tried) |

Switch it on, connect, read the firmware revision, subscribe, and send `b`.

## Pairing

None needed.

## Protocol Summary

It advertises a name starting `Ganglion`. Commands are single letters: `b` starts and `s` stops.

Firmware 2 and 3 number their packets differently, so read `2a28` first:

| Packet | Firmware 2 | Firmware 3 |
|---|---|---|
| Raw 24-bit | 0 | none |
| 18-bit with accelerometer | 1-100, differences | 0-99, whole samples |
| 19-bit | 101-200, differences | 100-199, whole samples |
| Contact test | 201-205 | 201-205 |

One count is 0.001869917138805 µV at 24 bits.

See `device-specs/devices/openbci-ganglion.yaml` for the full spec.
