# LiTime Bluetooth Battery

> **Status**: Spec Available (from four open clients; not run on our hardware)
> **Protocol**: BLE
> **Manufacturer**: LiTime
> **Manufacturer Status**: Active

## Overview

LiFePO4 batteries from LiTime, and its sister brands Redodo and Power Queen, with a built-in Bluetooth BMS. One request returns everything: cells, current, temperatures, charge and health. No account and no pairing.

The machine-readable spec is [`device-specs/devices/litime-bluetooth-battery.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/litime-bluetooth-battery.yaml).

## How sure are we?

**Well supported.** The request, cell voltages, current, temperatures and capacity. Four clients agree, and a sample reply is a test vector.

**Maybe.**

- Pack voltage. Clients disagree on offset 8 or 12. We chose 8, because in the sample offset 12 is exactly the sum of the cells.
- Total discharged: the unit is not settled, so it stays raw.
- Alarm fields: zero means fine, but the bits are not decoded.
- Temperature sensors 3 to 5.

**Not known.** The discharge switch and power-off. The vendor app has them, but we do not have the commands.

## Protocol Summary

| UUID | Use |
|------|-----|
| `0000ffe0-0000-1000-8000-00805f9b34fb` | Service, very common on other products |
| `0000ffe1-0000-1000-8000-00805f9b34fb` | Replies |
| `0000ffe2-0000-1000-8000-00805f9b34fb` | Requests |

Request: `00 00 04 01 13 55 AA 17`

Reply, 105 bytes, little-endian: `00 00`, length, `01 93 55 AA`, data, and the sum of all earlier bytes.

## Initial Setup

None for reading. If the battery does not appear, put a LiFePO4 charger on it for 3 to 10 seconds. **Factory reset**: not known.

| Property | Value |
|----------|-------|
| FCC ID | 2BDSV12V100 (12 V 100 Ah Group 24) |
| Pairing required | No |

## References

- [chadj/litime-bluetooth-battery](https://github.com/chadj/litime-bluetooth-battery)
- [mirosieber/Litime_BMS_ESP32](https://github.com/mirosieber/Litime_BMS_ESP32)
