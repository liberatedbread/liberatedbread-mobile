# Votol EM motor controllers

> **Status**: Spec Available (untested)
> **Protocol**: Serial (UART), CAN
> **Manufacturer**: Votol (SiAECOSYS)
> **Manufacturer Status**: Active

## Overview

Controllers for the motors of electric scooters and motorcycles. A serial port gives voltage, current, speed, temperatures and faults.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `wired` |
| Confidence | medium (not tried here) |

Connect a serial adapter to the programming port. Put the vehicle on a stand first.

## Pairing

None on the wire. Bluetooth adapters need their own pairing.

## Protocol Summary

Send 24 bytes and get 24 back:

`c9 14 02 53 48 4f 57 00 00 00 00 00 aa 00 00 00 18 aa 00 00 00 00 c4 0d`

The last byte but one is the XOR of all bytes before it. In the answer, bytes 5 and 6 are the
voltage in tenths and bytes 14 and 15 the speed in rpm. The spec has the rest and the fault bits.

## How sure are we?

- **Good:** The serial question and answer. Two open clients agree and the checksums fit.
- **Good:** The fault bits, from the maker's table.
- **Maybe:** The CAN speed. Sources name 250 kbit/s, 500 kbit/s and 1 Mbit/s.
- **Maybe:** The baud rate. Try 115200, then 9600.
- **Not known:** The baud rate and CAN speed of each model.
- **Not known:** Whether a Bluetooth adapter on the port uses the same frames.
- **Not known:** Factory reset.

See `device-specs/devices/votol-controller.yaml` for the full spec.
