# Seplos BMS V2

> **Status**: Spec Available (from two open clients; not run on our hardware)
> **Protocol**: BLE
> **Manufacturer**: Seplos
> **Manufacturer Status**: Active

## Overview

Older Seplos boards (10E, 16E, V2.0) in 48 V rack batteries. They advertise as `BP` and two digits. A client reads every cell, temperature and limit with no pairing. The newer boards use a different protocol: see [Seplos BMS 3.0](seplos-bms-v3.md).

The machine-readable spec is [`device-specs/devices/seplos-bms-v2.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/seplos-bms-v2.yaml).

## How sure are we?

**Well supported.** Framing, checksum and live data: two open clients agree, and a sample reply is a test vector.

**Maybe.**

- Two sources disagree on which switch bit is charge and which is discharge.
- The numbers for the inverter CAN protocol. The vendor app is said to send different ones. We list the values the firmware reports back.
- Where the CAN number sits in the device-info reply.
- `0x62` and `0x44` are listed but not understood.

## Protocol Summary

| UUID | Use |
|------|-----|
| `0000ff00-0000-1000-8000-00805f9b34fb` | Service, also used by JBD boards |
| `0000ff01-0000-1000-8000-00805f9b34fb` | Replies |
| `0000ff02-0000-1000-8000-00805f9b34fb` | Requests |

Request: `7E 10 address 46 message length(2) data CRC(2) 0D`. Reply: `7E 14 address message return-code length(2) data CRC(2) 0D`. Both use CRC-16/XMODEM, high byte first, over everything between `7E` and the CRC.

Read live data: `7e 10 00 46 61 00 01 00 f7 c1 0d`

**Trap.** The Bluetooth module can drop `AT` text into the stream. Check the CRC and resynchronise.

## Initial Setup

None. No pairing. **Factory reset**: not known.

## References

- [patman15/aiobmsble](https://github.com/patman15/aiobmsble)
- [flip555/seplos-v2-esp32-ble](https://github.com/flip555/seplos-v2-esp32-ble)
