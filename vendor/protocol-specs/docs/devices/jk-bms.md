# JK-BMS (Jikong Smart BMS)

> **Status**: Spec Available (checked against public captures of real boards; not run on our hardware)
> **Protocol**: BLE
> **Manufacturer**: Chengdu Jikong Technology Co., Ltd.
> **Manufacturer Status**: Active

## Overview

JK-BMS boards protect and balance lithium packs, from small e-bike boards to the PB series used with home inverters. The board talks Bluetooth directly to a phone. A client can read every cell, and can switch charging, discharging and balancing. There is no pairing, and no password the board itself checks.

The machine-readable spec is [`device-specs/devices/jk-bms.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/jk-bms.yaml).

!!! warning "This interface switches a battery"
    Turning discharge off cuts power to everything the pack feeds. Settings writes can remove overcharge protection.

## How sure are we?

**Well supported.** Request and reply frames, device info, and live data for hardware 8 and newer. Two frames from public captures of real boards are test vectors in the spec. Register numbers match between an open client and the vendor app.

**Maybe.**

- Erase: we know the register, but the rest of the frame is a guess. Shutdown, restart and factory reset come from an open client. No control is bound to any of them.
- The status broadcast without a connection is in the vendor app's code, but no capture shows it.
- Temperature sensor 5 may be a second MOSFET sensor.
- On JK04 boards, pack current and charge level are not identified.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | JK-B1A/B2A/B5A, JK-BD4A/BD6A, JK_PB series and others |
| Radio | BLE |
| FCC ID | None found |
| Advertised name | The model, for example `JK_B2A20S20P`. Owners can change it |

| Layout | Hardware version | Model name style | Values |
|---|---|---|---|
| JK02_32S | 11 and later | `JK_…` | integers |
| JK02_24S | 7 to 10 | `JK-…` | integers, most offsets 32 lower |
| JK04 | 3 | `JK-…` | 32-bit floats |

**Read the hardware version first.** All three layouts use the same frame type, and the wrong one gives believable nonsense.

## Initial Setup

No setup. Connect, subscribe, send device info, then cell info. The board then streams about two frames a second.

**Factory reset**: the vendor app has one. What it restores is not known. **Rebinding**: not applicable.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| One central at a time | Probably (community guide) |
| Confidence | medium |

## Protocol Summary

| UUID | Name | Description |
|------|------|-------------|
| `0000ffe0-0000-1000-8000-00805f9b34fb` | JK UART bridge | Shared by many products |
| `0000ffe1-0000-1000-8000-00805f9b34fb` | Requests and replies | Some boards list it twice: choose by property |

Request, 20 bytes:

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 4 | `aa 55 90 eb` |
| 4 | 1 | Register or command |
| 5 | 1 | Value length |
| 6 | up to 13 | Value, little-endian, then zeros |
| 19 | 1 | Sum of bytes 0-18 |

Reply, 300 bytes: `55 aa eb 90`, type (`01` settings, `02` live, `03` device info), counter, data, and the sum of bytes 0-298.

**Traps.** Replies come in pieces. Some boards insert the text `AT` and a line end. The device-info frame holds both passcodes and the serial number, so do not log it.

## References

- [syssi/esphome-jk-bms](https://github.com/syssi/esphome-jk-bms)
