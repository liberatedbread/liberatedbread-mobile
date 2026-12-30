# Levi's Trucker Jacket with Jacquard by Google (2017)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Levi's and Google
> **Manufacturer Status**: Abandoned

## Overview

A denim jacket with 15 conductive threads in the left cuff and a tag that snaps into it.
Google ended the app in April 2023. The tag still sends what the threads feel over plain
Bluetooth, so a program can recognise gestures by itself.

The facts come from a
[web page from 2018](https://github.com/alanross/google-jacquard). This project has not
tried them on a jacket. The jackets, bags and shoes from 2019 have a newer tag and are
not covered.

Machine-readable spec: `device-specs/devices/levis-jacquard-jacket.yaml`. Where this page
and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `Jacquard` |
| Passphrase protection | not_applicable (no network) |
| Confidence | low (one public source; not replayed) |

Charge the tag over USB, snap it into the cuff and connect. Whether a tag that belonged
to an account has to be reset first is not recorded.

## Pairing

Unknown. The web page never asks for it, but a browser may pair silently.

## Protocol Summary

Service `d45c2000-4270-a125-a25d-ee458c085001`:

| Characteristic | Use |
|----------------|-----|
| `d45c2010-4270-a125-a25d-ee458c085001` | Threads: subscribe |
| `d45c2080-4270-a125-a25d-ee458c085001` | Light: write pattern (0 to 33), duration, brightness |
| `d45c2030-4270-a125-a25d-ee458c085001` | Gestures. Never read by anyone yet |

A thread packet is a 2-byte counter and 16 bytes:

- **Counter 0**: one full frame, with how near a hand is and then the 15 threads.
- **Counter 2 higher than before**: two packed frames of 8 bytes. Each half byte is a step
  to add to the last frame.
- **Anything else**: a packet was lost. Wait for counter 0.

The spec has the table of steps and worked packets.

## References

- [google-jacquard](https://github.com/alanross/google-jacquard)
