# Huawei Watch Fit 4

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (RFCOMM)
> **Manufacturer**: Huawei
> **Manufacturer Status**: Active

## Overview

**This watch does not use BLE for data.** It only advertises on BLE. Everything
else goes over Bluetooth Classic, so a BLE-only program cannot control it.

To use the watch without Huawei's app, use
[Gadgetbridge](https://gadgetbridge.org/gadgets/wearables/huawei-honor/). It
needs no Huawei account. Its support for this watch is marked experimental.

## Setup and Pairing

Start pairing on the watch. Pair from the phone; there is no code to type. Then
open the service `82ff3820-8411-400c-b85a-55bdb32cf060`. It was on channel 16.

Before most commands work, the phone and watch agree on a key. The spec lists
the steps. Gadgetbridge has the full method.

## Protocol

A frame is `5a`, a length, a slice flag, a service, a command, a list of fields
and a CRC. Numbers are high byte first. The CRC is CRC-16/XMODEM over everything
before it.

Each field is a tag, a length and a value. Encrypted messages use three fields:
`7c`, `7d` (IV) and `7e` (data), with AES-GCM.

| Service and command | Use |
|---|---|
| `01 01` | Start a session |
| `01 08` | Battery |
| `01 27` | Battery changed, sent by the watch |
| `28 02` to `28 07` | Send a file |

Watch faces from the shop need a licence from Huawei. Firmware needs Huawei's
signature.

## How sure are we?

**Well supported:** the services, the frame and the CRC, checked on 1,680
recorded frames. The encryption, checked on 728. The first message, which is
copied from the recording.

**Maybe:**

- What most commands mean. The names come from Gadgetbridge.
- A second service on channel 17 is probably a data channel. It was not used.
- The list of related Huawei and Honor watches. It comes from code only.

**Not known:** services `16`, `30` and `39`, and whether the Fit 4 Pro differs.

## References

- [Gadgetbridge: Huawei and Honor](https://gadgetbridge.org/gadgets/wearables/huawei-honor/)
- [Gadgetbridge issue 6098](https://codeberg.org/Freeyourgadget/Gadgetbridge/issues/6098)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/huawei-watch-fit-4.yaml)
