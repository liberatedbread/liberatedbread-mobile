# Honeywell HPA250B Bluetooth Air Purifier

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Kaz (Honeywell brand)
> **Manufacturer Status**: Unsupported

## Overview

A room air purifier with four fan modes, automatic VOC and pollen modes, a timer and a
panel light. All of them can be controlled, and the state and filter life read.

> **Caution:** this switches a mains fan. Commands toggle, so check the state after each one.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

What the purifier calls itself in a scan is not recorded, so pick it from the list or enter
its address. After connecting, subscribe to `ffe4`, then write `MAC+` and the purifier's own
six-byte address to `ffe9`. It answers with its state.

## Pairing

None. The address message is not a secret.

## Protocol Summary

A command is 20 bytes to `ffe9`: `a5`, two bytes of buttons, then zeros. Each is a button
press, never a setting.

| Second byte | Button | Third byte | Button |
|---|---|---|---|
| `01` | Power | `01` | Timer up |
| `02` | Germ | `02` | Timer down |
| `04` | General Clean | `04` | Panel light |
| `08` | Allergen | `08` | Pollen |
| `10` | Turbo | | |
| `20` | Auto VOC | | |

The state on `ffe4` also starts `a5`. `a5 07 05 00 0a` means on, Auto VOC and Pollen, VOC
light amber, panel dim, timer 10. Zeros at the end may be missing.

See `device-specs/devices/honeywell-hpa250b.yaml` for the full spec.

## References

- [hpa250b-ble](https://github.com/v-yarotsky/hpa250b-ble)
- [Honeywell HPA250B for Home Assistant](https://github.com/Zenith08/Honeywell-HPA250B)
- [Honeywell air purifier support](https://www.honeywellpluggedin.com/honeywell_support_airpurifiers/)
