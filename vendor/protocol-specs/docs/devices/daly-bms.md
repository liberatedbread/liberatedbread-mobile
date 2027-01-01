# Daly Smart BMS

> **Status**: Spec Available (from vendor documents, app analysis and two public captures; not run on our hardware)
> **Protocol**: BLE
> **Manufacturer**: Dongguan Daly Electronics Co., Ltd.
> **Manufacturer Status**: Active

## Overview

Daly makes battery management boards for lithium packs. A Bluetooth module on the board bridges the phone to the board's serial port. A client can read cells, temperatures, current and faults, and can switch charging and discharging. There is no pairing and no password at the BMS.

The machine-readable spec is [`device-specs/devices/daly-bms.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/daly-bms.yaml).

!!! warning "This interface switches a battery"
    Turning the discharge MOSFET off cuts power to everything the pack feeds. Anyone in Bluetooth range can do it.

## How sure are we?

**Well supported.** The `0xD2` generation: GATT, frame, CRC, runtime map, clock write and balancer switch appear in public captures of real packs and match the vendor document. The charge and discharge switches are in the vendor document and both apps' code.

**Maybe.**

- The `0x81` generation comes from app code and community clients. We have no capture.
- The legacy `0xA5` frame over Bluetooth comes from one community client and a wired vendor document. The current vendor apps do not use it for readings.
- The order of the two bytes in each fault register is not settled.
- Restart, shutdown, reset and zero-current registers are documented, but the value to write is our guess.
- The Wi-Fi module's LAN port (TCP 9999) is from app code only.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | H, K, M, S series (`0xD2`); newer boards (`0x81`); J, T, A, U, W, ND series (`0xA5`, per a community list) |
| Radio | BLE. Modules seen: Hi-Link HLK-B40, and an older TI module |
| FCC ID | 2BRGN-DL-BTSW is Daly's Bluetooth switch accessory, not the board |
| Advertised name | `DL-` plus 12 hex digits |

## Initial Setup

No setup. Connect, subscribe to `fff1`, and send the runtime read. If nothing comes back, try the `0x81` read, then the `A5` read.

**Factory reset**: not known. **Rebinding**: not applicable.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| One central at a time | Unknown |
| Confidence | medium |

## Protocol Summary

| UUID | Name | Description |
|------|------|-------------|
| `0000fff0-0000-1000-8000-00805f9b34fb` | Data service | UART bridge. Shared by many products |
| `0000fff1-0000-1000-8000-00805f9b34fb` | Notify | Replies |
| `0000fff2-0000-1000-8000-00805f9b34fb` | Write | Requests |
| `0000fff3-0000-1000-8000-00805f9b34fb` | Write | Bluetooth module AT commands |

| Generation | Request starts | Reply starts | Check |
|---|---|---|---|
| `0xD2` | `d2 03` | `d2 03` | CRC-16/MODBUS, low byte first |
| `0x81` | `81 03` | `51 03` | CRC-16/MODBUS, low byte first |
| `0xA5` | `a5 80 <id> 08` | `a5 01 <id> 08` | sum of 12 bytes |

**Traps.** A notification can hold several replies. Function `0x10` has no byte-count byte. An echo with a bad CRC was seen once, so read a register back after writing it.

The vendor's SMART BMS app also fetches a lock value from its cloud and writes it to register `0xE2`. Other clients should leave that register alone.

## References

- [syssi/esphome-daly-bms](https://github.com/syssi/esphome-daly-bms)
- [fl4p/batmon-ha](https://github.com/fl4p/batmon-ha)
- [maland16/daly-bms-uart](https://github.com/maland16/daly-bms-uart)
