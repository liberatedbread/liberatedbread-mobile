# Zephyr BioHarness 3 and HxM BT

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic
> **Manufacturer**: Zephyr Technology (Medtronic)
> **Manufacturer Status**: Unsupported

## Overview

Chest straps that send data over a Bluetooth Classic serial link. The HxM sends heart rate,
speed and distance by itself. The BioHarness sends a summary, ECG, breathing and motion when
asked.

For training and research. Not for diagnosis, patient monitoring or alarms.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, pair once |
| Method | `bt_classic_pairing` |
| Confidence | medium (from the HxM guide and pyzephyr, not tried) |

Wet the pads, put the strap on, pair in the Bluetooth settings and open the serial port.
iPhone and iPad apps cannot open this kind of link.

## Pairing

The HxM's PIN is `1234`. The BioHarness's PIN is not confirmed. The HxM takes one connection at a time.

## Protocol Summary

A frame is `02`, message number, payload length, payload, CRC-8 of the payload and `03`. The CRC
uses polynomial `0x8C`, low bit first, starting from 0. The frame and CRC held for every frame
in pyzephyr's published recordings from both products.

| Message | From | Contents |
|---|---|---|
| `26` | HxM | Battery, heart rate, beat times, distance, speed, strides |
| `2b` | BioHarness | Heart rate, breathing rate, skin temperature, posture, activity |
| `21`, `22`, `24`, `25` | BioHarness | Breathing, ECG, time between beats, motion |

Send the BioHarness `start_summary`, and `keep_alive` about every 2 seconds.

See `device-specs/devices/zephyr-bioharness.yaml` for the full spec.
