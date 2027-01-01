# COROS PACE 3

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: COROS
> **Manufacturer Status**: Active

## Overview

A running watch. Battery uses the standard Bluetooth service. Find My Watch is
the one COROS command that is well understood. Activities cannot be read yet.

## Setup and Pairing

Close the COROS app and connect. The name starts with `COROS PACE 3`. Subscribe
to `6e400003-b5a3-f393-e0a9-77656c6f6f70` and write to
`6e400002-b5a3-f393-e0a9-77656c6f6f70`. These look like Nordic UART, but the
ending is different.

Whether the watch answers before the app's opening exchange is not known. The
spec lists that exchange.

## Protocol

A frame is the command, a fragment byte, the data and a checksum. The checksum
is the low byte of the sum of the **data only**. Fragment byte `00` means last
or only, and `01` means more follows.

Files use a second pair of characteristics, with the normal Nordic UART numbers.

## How sure are we?

**Well supported:** the services, the frame and the checksum. The checksum held
for all 125 frames in two recordings of one watch.

**Maybe:**

- What most commands mean. The bytes are real, and the names are guesses.
- The time format: seconds since 2014, and a time zone in 15-minute steps. It fits both recordings.
- Message `04` probably means that someone dismissed the find alert.

**Not known:** the activity format, how to stop the find alert from the phone,
and whether other COROS watches are the same.

## References

- [Gadgetbridge issue 3929](https://codeberg.org/Freeyourgadget/Gadgetbridge/issues/3929)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/coros-pace-3.yaml)
