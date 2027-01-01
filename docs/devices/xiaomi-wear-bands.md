# Xiaomi bands and watches (Mi Fitness)

> **Status**: Spec Available (untested)
> **Protocol**: BLE, Bluetooth Classic serial
> **Manufacturer**: Xiaomi
> **Manufacturer Status**: Active

## Overview

Newer Xiaomi bands and watches. The open app Gadgetbridge works
with many of them offline, once the key of the band is known.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `cloud_account` |
| Confidence | low (not tried here) |

Bind the band in the Mi Fitness app once. That makes the 16-byte key that every client needs.

## Pairing

The app and the band sign in with that key before any data flows. Both sides send 16 random bytes,
derive keys with HKDF-SHA256 and encrypt with AES. The steps are in the spec.

## Protocol Summary

Service `fe95`. Messages go to `0052` and come from `0051`. Activity data comes from `0053`.
Some models use `005f` and `005e` in their place, others a Bluetooth serial link with this frame:

`ba dc fe | channel and flags | length | operation | counter | kind | data | ef`

## How sure are we?

- **Good:** The roles of the characteristics and the serial frame. The app shows both directly.
- **Good:** Names, the newer `a5 a5` frame, sign-in and encryption, from Gadgetbridge.
- **Maybe:** That the name and `fe95` come in the same packet.
- **Not known:** Which LE models use `0051` to `005a` and which use `005e` and `005f`.
- **Not known:** Factory reset.

See `device-specs/devices/xiaomi-wear-bands.yaml` for the full spec.
