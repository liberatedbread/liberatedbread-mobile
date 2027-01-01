# ZHIYUN camera gimbals

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Guilin Zhishen (ZHIYUN)
> **Manufacturer Status**: Active

## Overview

Camera stabilisers with motors. An open client can turn them, change the mode and read the angles over Bluetooth LE.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried here) |

Pair once without a code, then connect.

## Pairing

A Crane M3 hangs up unless it is bonded. On Linux, run untrust after pairing.

## Protocol Summary

Write to `d44bc439-abfd-45a2-b575-925416129600` in service `fee9`, listen on `…9601`:

`24 3c | length (2) | 18 12 | counter | 01 | command | data (3) | CRC-16/XMODEM (2)`

Numbers have the low byte first. Movement stops 200 ms after the last command. The older format
of the Rider-M is in the spec.

## How sure are we?

- **Good:** Frames, tilt, pan, modes and angles on a Crane M3. They were measured by the open client's author.
- **Maybe:** Other models may use another format. Two open clients even disagree about the order of the data bytes.
- **Good:** how to recognise one. The app looks for company number `0x0509` in the advertisement. The model
  code follows, low byte first, and the spec lists the codes.
- **Maybe:** fee9 belongs to a chip maker, so it is a weak sign by itself.
- **Not known:** Which format each model speaks.
- **Not known:** The advertised names of the Crane and Weebill models.
- **Not known:** Whether models other than the Crane M3 need a bond.

See `device-specs/devices/zhiyun-gimbal.yaml` for the full spec.
