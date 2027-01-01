# Ankuoo NEO

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (encrypted UDP on port 80, BroadLink)
> **Manufacturer**: Ankuoo
> **Manufacturer Status**: No longer supported

## Overview

A WiFi plug and an in-wall switch from about 2015, made with BroadLink's module. The NEO PRO
also measures power. The vendor app is gone from Google Play, but the plug can be controlled
at home without it.

Machine-readable spec: `device-specs/devices/ankuoo-neo.yaml`. Where this page and the spec
disagree, the spec wins.

## Hardware

| Model | Product number |
|-------|----------------|
| NEO, plug or wall switch | `0x2717` |
| NEO PRO, with power measurement | `0x2716` |

Other Ankuoo products, such as the REC, use other makers' modules and are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, 2.4 GHz WiFi |
| Method | The plug's own network, from a program |
| Confidence | medium |

1. Hold the button for 5 seconds and release it. The WiFi light flashes fast.
2. Hold it again until it flashes slowly, and join the plug's own network. Other BroadLink
   devices call it `BroadlinkProv`.
3. Send it your network's name and password.
   [python-broadlink](https://github.com/mjg59/python-broadlink) has a function for this.

Steps 2 and 3 are known from BroadLink's other devices. We have no report from a NEO.

**Factory reset**: step 1 puts the plug back into set-up mode.

**Rebinding to a new network**: set it up again.

## Pairing

None. The plug gives a key to anyone on the network who asks.

## Protocol

1. **Search**: send 48 bytes to UDP port 80 as a broadcast. The answer has the product
   number, the MAC address and the name.
2. **Log in**: send a type `65` packet with the public start key. The answer has your own key
   and client number.
3. **Command**: send type `6a` packets, encrypted with your key.

| Command | First bytes of the text | Answer, byte 4 |
|---------|-------------------------|----------------|
| On | `02 00 00 00 01` | |
| Off | `02 00 00 00 00` | |
| State | `01` | 0 is off |
| Power, NEO PRO only | `04` | Bytes 4 to 6, in milliwatts |

The cipher is AES-128-CBC. The checksum is `0xbeaf` plus the sum of the bytes, low 16 bits.
The spec has the packet layout and a worked example.

## How sure are we?

**Well supported**: python-broadlink lists both products by number and has the whole
protocol. The vendor app has the same product numbers, header and checksum.

**Not checked**: we have no record of a real NEO on the air.

**Maybe**:

- The set-up from a program comes from other BroadLink devices.
- Ankuoo says the plug needs the internet. Some BroadLink firmware restarts without it,
  unless a client sends a small packet every two minutes. Nobody has looked at a NEO.
- Older notes call the checksum start `0xbeef`. That is a slip: the app has 48815, which is
  `0xbeaf`.

## References

- [python-broadlink](https://github.com/mjg59/python-broadlink)
- [Ankuoo NEO user manual (PDF)](https://www.ankuoo.com/pro1/DE-and-ES/User%20Manual%20%28English%29.pdf)
- [Diagonactic/Ankuoo](https://github.com/Diagonactic/Ankuoo), early notes
