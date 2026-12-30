# PulsePet GoBone

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: PulsePet
> **Manufacturer Status**: Shutdown

## Overview

A motorized bone on two wheels that a dog chases, sold from 2017. The maker is gone and
the app was withdrawn, but the toy only ever used Bluetooth. A phone can drive it or
start its automatic play.

The facts come from reading the Android app. This project has not tried them on a device.

Machine-readable spec: `device-specs/devices/pulsepet-gobone.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | Not recorded. Choose it by hand and confirm with the firmware version |
| Passphrase protection | not_applicable (no network) |
| Confidence | low (app review only) |

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Not known |
| Bonding | Not known |

## Commands

Write to `6e400002-b5a3-f393-e0a9-e50e24dcca9e` and subscribe to
`6e400003-b5a3-f393-e0a9-e50e24dcca9e`. Every message starts with `fa 10`.

| Bytes after `fa 10` | What it does | Answer |
|---|---|---|
| `01` | Firmware version | `81` |
| `02` | Hardware version | `82` |
| `0b` | Serial number | `8b` |
| `06 aa` | Read the mode | `86` |
| `06 00` | Remote mode | |
| `06 f4 00` | Automatic play | |
| `03 <right> <left>` | Motors, −127 to 127 each | `83` |
| `03 00 00` | Stop | `83` |
| `08 <step>` | Read a step of the play program | `88` |

!!! warning "First drive"
    Which way each wheel turns is not known, and neither is whether the toy stops when
    the phone goes away. Hold it off the floor, and send stop when done.

## References

- Research note: `research-notes/gobone-smart-bone.md`, with the app version and its hash
