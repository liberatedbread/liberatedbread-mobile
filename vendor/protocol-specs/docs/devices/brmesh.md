# BRmesh Lights (BroadLink FastCon)

> **Status**: Identify-only (untested; commands are advertisements, which the spec format can't describe yet)
> **Protocol**: BLE (advertisements, no connection)
> **Manufacturer**: Various. The app is BRmesh; the protocol is BroadLink's FastCon
> **Manufacturer Status**: Active

## Overview

Flood lights, bulbs and ceiling lights that come with the BRmesh app. You don't connect to
them. The phone broadcasts a Bluetooth advertisement with the command inside, and the lamps
listen. They never answer, so repeat each command.

Machine-readable spec: `device-specs/devices/brmesh.yaml`. Where this page and the spec
disagree, the spec wins.

## Which lamps

Go by the app on the box: **BRmesh** or a BroadLink FastCon app. MELPO, SOLLA, Neliwo and iLC
have sold such lamps, but not every model of theirs is one. **BRlight** is a different app for
standard Bluetooth Mesh lamps.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, once per lamp |
| Method | The BRmesh app |
| Confidence | medium |

1. Switch the lamp on and add it in the app. It blinks.
2. Get the mesh key and the lamp's number from your own phone.
   [esphome-fastcon](https://github.com/dennispg/esphome-fastcon) explains how.

**Factory reset**: not recorded. Remove the lamp in the app.

**Rebinding**: probably needs a new set-up, because a lamp keeps one key.

## Pairing

There is no connection. A 4-byte mesh key tells one house from the next. It gives no real
protection: anyone who hears a command can work it out.

## The packet

The advertisement is `02 01 1a 1b ff f0 ff` and 24 bytes.

1. Build 16 bytes: type, sequence number, last byte of the key, checksum, and 12 bytes of
   command.
2. XOR the first four with `5e 36 7b c4` and the rest with the mesh key.
3. Put six fixed bytes in front and a CRC-16 behind.
4. Whiten it like Bluetooth channel 37.

To control a lamp, the command is `72`, the lamp's number, and six bytes:

| Byte | Meaning |
|------|---------|
| 0 | `80` for on, plus brightness 0 to 127. `00` is off |
| 1, 2, 3 | Blue, red, green |
| 4, 5 | Warm white, cold white |

The spec has the exact rules, groups and three worked packets.

## How sure are we?

**Well supported**: the packet. Open clients and the vendor's own library agree, and our test
rebuilds a packet that someone else published.

**Only computed**: our two colour and off packets use a made-up key. We haven't compared them
with a real one.

**Maybe**:

- Pairing comes from two open projects that added real lamps. One calls it flaky.
- Effects are less certain than colour and white.
- Newer BroadLink products use longer packets, which are not covered.
- We don't know whether lamps pass commands on to each other.

## References

- [esphome-fastcon](https://github.com/dennispg/esphome-fastcon)
- [KDragon75/fastcon notes](https://github.com/KDragon75/fastcon/tree/8dc7103d49f51f05edb6afd3b03a920fd499b436)
