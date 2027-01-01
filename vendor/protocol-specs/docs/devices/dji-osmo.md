# DJI Osmo Action and Osmo 360

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: DJI
> **Manufacturer Status**: Active

## Overview

Action cameras that take a BLE remote. DJI publishes the protocol with an example, so a
program can record, change the mode, read the state and send a GPS position.

Machine-readable spec: `device-specs/devices/dji-osmo.yaml`. Where this page and the spec
disagree, the spec wins.

| Model | Device number |
|-------|---------------|
| Osmo Action 4 | `ff33` |
| Osmo Action 5 Pro | `ff44` |
| Osmo Action 6 | `ff55` |
| Osmo 360 | `ff66` |

The Osmo Nano, Pocket, Mobile and DJI Mic are not in DJI's document. Open projects for some of
them are in the references.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, but pair once |
| Method | BLE, accept on the camera's screen |
| Confidence | medium |

A new camera probably has to be activated with the DJI Mimo app first.

**Factory reset**: not in DJI's document. Look in the camera's menu.

**Rebinding**: nothing to do. The camera remembers your remote.

## Pairing

1. Find a DJI camera: company id `0x08aa`, and `fa` as the third byte after it.
2. Connect, and subscribe to `0000fff4-0000-1000-8000-00805f9b34fb`.
3. Write to `0000fff5-0000-1000-8000-00805f9b34fb`: connect request with check 1 and a random number.
4. The camera shows the number. Accept it there.
5. The camera sends its own connect request. Answer it.

Next time, use check 0 and the camera won't ask.

## Protocol

`aa`, length (2), type, `00`, zero (3), sequence (2), CRC16 (2), set, command, payload, CRC32 (4)

All numbers are low byte first. Both checksums start at `0x3aa3`.

| Set, command | Meaning |
|--------------|---------|
| `00 19` | Connect |
| `1d 03` | Start or stop recording |
| `1d 04` | Change the mode |
| `1d 05`, answer `1d 02` | State: battery, recording time, card space and more |
| `00 11` | Press a button |
| `00 17` | GPS position |
| `00 1a` | Sleep |
| `00 16` | Restart |

A sleeping camera wakes when you advertise a short packet with its address. The spec has it.

## How sure are we?

**Well supported**: everything above is from DJI. The two checksums work out on DJI's example.

**Not checked**: this project used no camera.

**Maybe**:

- Files over WiFi: the Mimo app holds three web addresses. Which camera answers which is not
  known.
- The third advertised byte `fa` may also match DJI cameras that don't take this remote.

## References

- [Osmo GPS Controller Demo](https://github.com/dji-sdk/Osmo-GPS-Controller-Demo), by DJI
- [node-osmo](https://github.com/datagutt/node-osmo), Action 3 to 5 and Pocket 3
- [lib-osmo-ble](https://github.com/yigitkonur/lib-osmo-ble), Pocket 3
- [osmo-mobile-ble](https://github.com/paichanut/osmo-mobile-ble), Osmo Mobile 8P
- [osmosis](https://github.com/KonradIT/osmosis), file downloads
