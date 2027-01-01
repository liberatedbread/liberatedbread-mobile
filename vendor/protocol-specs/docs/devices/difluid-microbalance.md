# DiFluid Microbalance

> **Status**: Spec available, untested
> **Protocol**: BLE GATT
> **Manufacturer**: DiFluid (active)

## Overview

A small coffee scale with a timer. A local client can read the weight, tare it and run the timer. No account is needed.

The machine-readable spec is [`difluid-microbalance.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/difluid-microbalance.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No |
| Found by | Name containing `Microbalance` or `DiFluid`, then service `000000ee` |
| Pairing | None |

**Factory reset**: not known.

## Protocol summary

Service `000000ee-0000-1000-8000-00805f9b34fb`, characteristic
`0000aa01-0000-1000-8000-00805f9b34fb`.

Frame: `df df`, function, command, length, data, sum of all earlier bytes.

| Action | Frame |
|---|---|
| Start weight | `df df 01 00 01 01 c1` |
| Grams | `df df 01 04 01 00 c4` |
| Tare | `df df 03 02 01 01 c5` |
| Start timer | `df df 03 02 01 00 c4` |
| Stop timer | `df df 03 01 01 00 c3` |

A weight frame has byte 3 equal to 0 and at least 19 bytes. Bytes 5–8 are the weight:
signed, big-endian, tenths of a gram. Byte 17 is the unit, 0 for grams.

## The second protocol

The vendor app uses characteristic `0000ff01` instead, with escaped frames, a Modbus CRC
and AES with a key built into the app. It carries battery, flow and all the settings. The
spec describes it in `protocol_details`.

## How sure are we?

**Fairly well supported**: weight, tare and timer. One open-source client uses them.

**Maybe**:

- The unit in byte 17, beyond 0 for grams.
- Everything on `ff01`. It was read from the app and nobody has tried it.
- The newer model on service `000000dd`. It may not speak the simple protocol.

## References

- [reaprime](https://github.com/tadelv/reaprime)
- [DiFluid R2 Extract](difluid-r2-extract.md)
