# Seplos BMS 3.0 (V3)

> **Status**: Spec Available (from one open client; not run on our hardware)
> **Protocol**: BLE
> **Manufacturer**: Seplos
> **Manufacturer Status**: Active

## Overview

The current Seplos boards for 48 V home batteries. Over Bluetooth they answer plain Modbus RTU. A client reads the whole stack or one pack at a time, with no pairing. Older `BPxx` boards use another protocol: see [Seplos BMS V2](seplos-bms-v2.md).

The machine-readable spec is [`device-specs/devices/seplos-bms-v3.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/seplos-bms-v3.yaml).

## How sure are we?

**Fairly well supported.** One open client works this way, and its sample replies decode to matching values.

**Maybe.**

- The advertised names. They come from one list, and matching on them alone is low confidence.
- Average, highest and lowest values in the pack block. We inferred them from one sample.
- Alarm bits are not named.
- We do not know that every BMS 3.0 type uses this map.

## Protocol Summary

| UUID | Use |
|------|-----|
| `0000fff0-0000-1000-8000-00805f9b34fb` | Service, very common on other products |
| `0000fff1-0000-1000-8000-00805f9b34fb` | Replies |
| `0000fff2-0000-1000-8000-00805f9b34fb` | Requests |

| Read | Registers | Content |
|---|---|---|
| Address 0, function 4 | 0x2000, 26 | System totals |
| Address 0, function 1 | 0x2200, 80 coils | Switches and alarms |
| Address 0, function 4 | 0x1300 and 0x1335, 53 each | Limits |
| Address 1-16, function 4 | 0x1000, 17 | Pack live data |
| Address 1-16, function 4 | 0x1100, 26 | Cells and temperatures |

Read pack 1: `01 04 10 00 00 11 34 c6`

**Trap.** 32-bit system values have the low word first.

## Initial Setup

None. No pairing. **Factory reset**: not known. No write command is known, so this is read only.

## References

- [patman15/aiobmsble](https://github.com/patman15/aiobmsble)
