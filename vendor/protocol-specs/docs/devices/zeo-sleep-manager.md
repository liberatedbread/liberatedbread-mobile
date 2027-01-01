# Zeo Sleep Manager Pro

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (RFCOMM)
> **Manufacturer**: Zeo
> **Manufacturer Status**: Shut down

!!! note
    This is not a medical device. Never wear the headband while it charges.

## Overview

A headband that works out sleep stages and sends them to a phone. Zeo closed in
2013. The headband keeps the night itself, so the cloud is not needed.

This is the phone model (FCC `WH4ZEO301`), not the older Zeo with a bedside
screen. An iPhone app cannot use it through Apple's BLE interface.

## Setup and Pairing

1. Charge it until the green light on the dock stops flashing.
2. Lift it off the dock. A blue light flashes. If it stops too soon, hold the button for 3 seconds.
3. Pair it in the phone's Bluetooth settings. Try `0000` if it asks for a PIN.
4. Open the service `56b32a76-479b-43d4-99ff-42d79823d0a6`.

## Protocol

| Byte | Meaning |
|---|---|
| 0 | `HMSG` |
| 4 | CRC, low byte first |
| 6 | Version, always 2 |
| 7 | Message type |
| 8 | 1 if an answer is wanted |
| 9 | Sequence number |
| 10 | Data length, low byte first |
| 12 | Data |

The CRC is CRC-16/CCITT-FALSE over everything from byte 6.

The sleep record (type 7) is 1,144 bytes. It holds totals, a stage for every 5
minutes and a stage for every 30 seconds. The spec has every offset.

**Be careful with `factory_reset`.** Nobody is left to repair a mistake.

## How sure are we?

No headband was used, and no recording exists.

**Well supported:** the frame, the CRC and the message sizes. Two separate apps
agree.

**Maybe:**

- The sleep record offsets. They come from the order in which the vendor app reads it, and they add up to the right size.
- The times in it are probably counts of 30 seconds.
- The PIN `0000`. It is the default in the app. The manual does not mention a PIN.

**Not known:** the Bluetooth name, and whether the headband answers a phone that
never had the vendor app.

## References

- [Zeo Sleep Manager setup (FCC WH4ZEO301)](https://fccid.co/api/files/s1/wh4zeo301_usersmanual_1529846_614a53f3d6.pdf)
- [GRC: Zeo resources](https://www.grc.com/zeo.htm)
- [Zeo headband care sheet (archived)](https://web.archive.org/web/20110304134429/http://www.myzeo.com:80/download/7_zeo_headband_pdf.pdf)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/zeo-sleep-manager.yaml)
