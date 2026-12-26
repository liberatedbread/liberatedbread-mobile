# Sensel Morph (USB)

> **Status**: Identify-only (not tested on hardware here)
> **Protocol**: USB serial, 115200 baud, binary registers
> **Manufacturer**: Sensel
> **Manufacturer Status**: Unsupported (product discontinued)

## Overview

The Morph is a flat pressure-sensitive pad that took magnetic overlays. Over USB it
gives up to 16 touches with position and force, or the whole pressure image. No
account or cloud is needed, and the maker's library is open source.

The musical overlays also work as ordinary MIDI over USB or Bluetooth without any of
this. Nobody has shown raw data over Bluetooth.

Machine-readable spec: `device-specs/devices/sensel-morph.yaml`.

## Reading it

Open the serial port the Morph adds, then read six letters to prove it is a Morph:

```text
send:    81 00 06
receive: 01 00 06 00 53 33 4E 53 33 31 8B     ("S3NS31")
```

| Action | Bytes |
|--------|-------|
| Read a register | `81`, register, size |
| Write a register | `01`, register, size, data, checksum |
| Ask for touches | `01 24 01 04 04` |
| Start scanning | `01 25 01 01 01` |
| Read one frame | `81 26 00` |
| Stop scanning | `01 25 01 00 00` |

The checksum is the low byte of the sum of the data. Numbers are little-endian.
Divide positions by 256 for millimetres on the unit that was measured; register `A0`
gives the real scale.

## Not known

How the maker's app loads new overlay layouts. Its download pages no longer work.

## References

- [sensel/sensel-api](https://github.com/sensel/sensel-api)
- [sensel/morph-docs](https://github.com/sensel/morph-docs)
