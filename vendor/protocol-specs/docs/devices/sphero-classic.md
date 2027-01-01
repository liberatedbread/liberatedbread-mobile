# Sphero (original, Bluetooth Classic)

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic RFCOMM/SPP
> **Manufacturer**: Sphero, Inc. (formerly Orbotix)
> **Manufacturer Status**: Unsupported

## Overview

The rolling robot balls that use Bluetooth Classic: **Sphero 1.0, Sphero 2.0 and SPRK Edition**. The maker published the protocol. SPRK+, BB-8, Ollie, Mini, BOLT and RVR use Bluetooth LE and are not covered.

**Safety:** keep 1 m of clear space, and have stop ready.

The machine-readable spec is `device-specs/devices/sphero-classic.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Name | `Sphero-` and three colour letters, such as `Sphero-RGB` |
| Service | `00001101-0000-1000-8000-00805f9b34fb` |
| FCC ID | SXO-SPV2 (Sphero 2.0) |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. Wake the ball. It blinks three colours.
2. Pair the Sphero whose letters match those colours.
3. Open SPP and send ping.

**Factory reset:** No factory reset was found in the documents.

**Rebinding:** A paired host can open SPP again. The ball can also look for its last host by itself.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `unknown` |
| Bonding | required |
| Confidence | medium |

No source gives a PIN.

## Protocol Summary

```
Command: ff ff DID CID SEQ DLEN data CHK
Reply:   ff ff code SEQ DLEN data CHK
Message: ff fe ID DLEN(2) data CHK
```

`DLEN` counts the data and the checksum. `CHK` is the ones complement of the sum
of the bytes after the two start bytes. Numbers are big-endian.

| Command | DID, CID | Data |
|---------|----------|------|
| Ping | `00 01` | none |
| Power state | `00 20` | none |
| Colour | `02 20` | red, green, blue, save |
| Back light | `02 21` | brightness |
| Roll | `02 30` | speed, heading (2), state |
| Stop | `02 30` | `00 00 00 00` |
| Sensor messages | `02 11` | rate, count, masks |

Example: `ff ff 00 01 52 01 ab` is ping with counter 52. The spec lists all the
others, with the sensor masks.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Packets, checksum, commands and masks, from the maker's document.

**Maybe**

- The second half of the Bluetooth-info reply. The document and the SDK differ.
- Three length bytes that the document misprints. The spec uses the length that its own rule gives.
- RFCOMM channel 1. Use SDP.

**Not known**

- The SDP channel on each model.
- The layout of the second half of the Bluetooth-info reply.
- Sensor units that the document leaves blank.
- Which commands Sphero 1.0 firmware lacks.
- Whether any model asks for a PIN.

## References

- [Sphero API 1.20](https://s3.amazonaws.com/docs.gosphero.com/api/Sphero_API_1.20.pdf)
- [sphero.js](https://github.com/orbotix/sphero.js)
- [sphero-linux-api](https://github.com/slock83/sphero-linux-api)
- [Sphero user manual](https://www.als.lib.wi.us/site/wp-content/uploads/2018/05/Sphero-User-Manual-1.pdf)
- [Connecting an original Sphero or Sphero 2.0](https://help.sphero.com/sphero-support/connecting-your-sphero-original-2011-or-sphero-2.0-2013-robot)
