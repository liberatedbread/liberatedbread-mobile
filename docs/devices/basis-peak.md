# Basis Peak

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Basis Science (Intel)
> **Manufacturer Status**: Shutdown

## Overview

A fitness watch with a heart rate sensor. It was recalled in 2016 because it could overheat, and
its service is closed. With this protocol a client can still read the watch and set its clock.

Do not wear it. Use it on a desk and do not leave it charging alone.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Account | The service is closed. The watch itself does not ask for one |
| First step | Pair, then set the clock |
| Confidence | medium (not tried by this project) |

Connect, pair, turn on notifications and ask for the version. Then set the clock.

## Pairing

The app pairs with the watch. We do not know if a code is shown.

## Protocol Summary

Write to `70d4d8f4-e9a9-412e-bc09-e8dc113dcdb9` and listen on
`70d4120e-e9a9-412e-bc09-e8dc113dcdb9`.

Each packet starts with a counter byte. Its top bit marks the last packet. The joined message has
a type byte, a group and action byte, a length of 2 bytes (low byte first) and the data. To ask
for the battery level, write `80 12 08 00 00`.

| Group | Use |
|---|---|
| 1 | Version, serial number, battery, charger |
| 3 | Recorded data |
| 4 | Clock, language, body profile |
| 6 | Notifications |
| 7 | Media |

See `device-specs/devices/basis-peak.yaml` for the full spec.

## How sure are we?

The packets and message numbers come from the app and fit together. The recorded blocks are not
decoded. The meaning of a few settings is not known. No watch was tried.

Firmware is written over message group 2. Flashing is advanced: an interrupted or wrong image can
brick the watch, so keep a known-good image and the vendor recovery path ready. The spec lists
its message numbers. No image is published here.

## References

- None recorded.
