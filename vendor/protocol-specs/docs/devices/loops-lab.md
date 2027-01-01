# Loops Lab Loopstage

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Loops Lab
> **Manufacturer Status**: Active

## Overview

A toy stage with eight places for figures. It tells the phone which figure
stands where, and the phone plays the music. **Only the battery level can be
read.** The messages for figures and lights are not decoded.

## Setup and Pairing

Turn it on with the side button. Magenta lights mean that it is ready. The name
starts with `LoopsStage_`. Only one phone can connect at a time.

The vendor app needs an account. There is a reset pinhole on the bottom. It
probably only restarts the stage.

## Protocol

| Service | Use |
|---|---|
| `abf0` | Messages, on `abf1` |
| `180f` | Battery |
| `180a` | Maker and model |
| `8018` | Firmware update |

Each figure holds an NTAG215 NFC tag.

!!! danger
    Do not write to service `8018`. The vendor's own notes warn that older
    firmware can break a stage for good.

## How sure are we?

No stage was used.

**Well supported:** the services. They were read from the firmware's own tables
and were the same in two versions.

**Maybe:**

- Messages on `abf1` are probably protobuf in a small wrapper. Older firmware used JSON text.
- The battery level probably follows the standard layout.

**Not known:** the message format, and whether the stage answers a phone that is
not logged in.

## References

- [Loops Lab setup](https://loopslab.com/pages/setup)
- [Loops Lab support](https://loopslab.com/pages/support-1)
- [FCC user manual (2BHVVLPS8S)](https://fccid.io/2BHVVLPS8S/User-Manual/User-Manual-7861348.pdf)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/loops-lab.yaml)
