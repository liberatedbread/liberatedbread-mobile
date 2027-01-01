# Soundbrenner metronomes

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Soundbrenner
> **Manufacturer Status**: Active

## Overview

Soundbrenner makes metronomes that vibrate on the wrist. A client can start and stop the
beat, and on a Pulse also set the tempo. It all works over Bluetooth without an account.

Machine-readable spec: `device-specs/devices/soundbrenner-pulse.yaml`. Where this page
and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

1. Switch the metronome on, and remove it from the Bluetooth settings of the phone.
2. Connect to a device with one of the listed services.
3. On a Core, Core 2 or Spark, ask for an MTU of at least 35.
4. Subscribe to the play state, then start the metronome on the device.

## Pulse frames

| Bytes | Does |
|-------|------|
| `01 00 01 01` / `01 00 01 00` | Play / stop |
| `01 00 02 HH LL 00` | Tempo in whole beats per minute, high byte first |
| `01 00 02 LL MM HH fc 00` | Tempo times 10000, low byte first |
| `01 00 cf 34` | 4/4 time |

## Core, Core 2 and Spark

Write `01` to characteristic `920475b8-…` to play, `02` to stop.

The tempo is part of a 32-byte message with the whole rhythm, on `5ae0ba81-…`. It starts with the beats
per minute as a 4-byte float, high byte first. The spec has the layout.

## How sure are we?

- **Well supported:** the UUIDs, play and stop on all models, and the Pulse frames for tempo and time signature. They come from the app's code.
- **Less sure:** which Pulse firmware takes the old whole-number tempo and which the new one with four decimals.
- **From the code, not tried:** the 32-byte tempo and rhythm message of the Core family.
- Nobody outside the maker is known to have tried any of this.

## References

- [Pulse manual](https://www.soundbrenner.com/pages/manual-pulse-vibrating-metronome):
  Manual of the Soundbrenner Pulse.
- [Core and Spark
  manual](https://www.soundbrenner.com/pages/manual-core-and-spark-practice-companion):
  Manual of the Soundbrenner Core, Core 2 and Spark.
