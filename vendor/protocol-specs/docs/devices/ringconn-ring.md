# RingConn smart ring

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth LE
> **Manufacturer**: RingConn
> **Manufacturer Status**: Active

## Overview

A health ring. Two open clients read it without the maker's cloud:
[OpenCircuit](https://github.com/perezjuanj/OpenCircuit) for Gen 2 and 3, and
[SleepAsRingConn](https://github.com/Flexingg/SleepAsRingConn-) for Gen 2.

Machine-readable spec: `device-specs/devices/ringconn-ring.yaml`. Where this page and the spec
disagree, the spec wins.

## Identifying it

The name starts with `RingConn`. A Gen 2 is `RingConn Gen2-` plus the last two bytes of its address.
After connecting it has service `8327ad99-2d87-4a22-a8ce-6dd7971c0437`. Write to `8327ad98-…`, listen
on `8327ad97-…`.

## Talking to it

- **Bond first.** Without a Bluetooth bond the ring ignores all data commands.
- **Log in** on each connection. Send `01 00 00`. The answer is `81 00`, a challenge byte and a
  checksum. Hash two bytes with SM3: the XOR of the last three address bytes, then the challenge. Send
  `01 01`, the last three bytes of the hash, `00`.
- **Live heart rate**: send `02 00 ff ff ff ff 00 01 00`, `d0 00 00`, `06 01 00`, `07 00 00`, then
  `95 00 00` every 2 seconds. Byte 2 of the answer is the rate. Under 30 means no reading yet.
- **Status** messages start with `10` or `87`. Byte 1 is the battery in percent.

Answers end with the XOR of the bytes before. Commands end with `00` and have no checksum.

!!! warning
    The ring hands its stored history to one reader only. If you read it, the vendor app will not get it.

## Initial Setup

Put the ring in its charging case and add it in the RingConn app.

## How sure are we?

**Supported by a source**: all messages above, from the code and capture notes of the two open clients.

**Maybe**:

- This project has not used a ring.
- Whether the ring advertises the service is not recorded.
