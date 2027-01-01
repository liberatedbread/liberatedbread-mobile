# Colmi / Yawell smart rings

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Colmi / Yawell
> **Manufacturer Status**: Active

## Overview

Cheap health rings that use the QRing app: Colmi R02 to R12 and the Yawell
originals. You can read battery, steps, heart rate and SpO2 without the app or
an account.

Some rings sold as R02, R03 or R06 use other electronics and another app. Those
will not work. After you connect, check for the service
`6e40fff0-b5a3-f393-e0a9-e50e24dcca9e`.

## Setup and Pairing

No pairing. Close the QRing app, connect, subscribe to `6e400003-…` and write to
`6e400002-…`. Both end in `b5a3-f393-e0a9-e50e24dcca9e`.

## Protocol

Every command and reply is 16 bytes: the command, 14 bytes of data and a
checksum. The checksum is the low byte of the sum of the first 15 bytes. If the
top bit of the command is set in a reply, the command failed.

| To do this | Send (before the zeros and checksum) |
|---|---|
| Read the battery | `03` |
| Find the ring | `50 55 aa` |
| Start a live reading | `69`, kind, `01` |
| Stop it | `6a`, kind |

Sleep and SpO2 history use a second service, `de5bf728-…`, with longer replies.

## How sure are we?

**Well supported:** the frame, battery, steps, live heart rate and SpO2, and
heart rate history. An open client uses them, and its tests hold real replies.

**Maybe:**

- Stress, HRV, sleep and SpO2 history. They come from the vendor app. Nobody has published a reply.
- The time zone. The vendor app sets the ring to local time; the open client uses UTC.
- The short form of the sleep and SpO2 requests. The current vendor app sends one or two data bytes instead.
- Calories, stress and HRV have no known unit.

## References

- [colmi_r02_client](https://github.com/tahnok/colmi_r02_client)
- [colmi-docs](https://github.com/Puxtril/colmi-docs)
- [Gadgetbridge: Yawell rings](https://gadgetbridge.org/gadgets/rings/yawell/)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/colmi-yawell-rings.yaml)
