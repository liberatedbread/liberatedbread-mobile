# EPEVER Solar Charge Controller (built-in Bluetooth)

> **Status**: Spec Available (from an open client and the maker's Modbus map; not run on our hardware)
> **Protocol**: BLE
> **Manufacturer**: EPEVER
> **Manufacturer Status**: Active

## Overview

EPEVER solar chargers such as the XTRA-N G3 BLE and some Tracer CPN models have a Bluetooth module inside. It passes plain Modbus frames, so any app can read solar, battery and load values, and switch the load output. No cloud is needed.

The machine-readable spec is [`device-specs/devices/epever.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/epever.yaml).

## How sure are we?

**Well supported.** The characteristics, framing and live registers. A community project tested two models, and the maker published the register map.

**Maybe.**

- We do not know which service holds the characteristics. Search all of them.
- Battery voltage is at `0x3108` in one source and `0x331A` in another. Battery temperature has the same kind of conflict.
- Charging on/off, load test, restore defaults and clear totals come from a 2015 document for wired models. Nobody has reported trying them over Bluetooth, so no control is bound to them.
- The name prefix `HN_` is short, so a match is low confidence.

## Protocol Summary

| UUID | Use |
|------|-----|
| `00002b10-0000-1000-8000-00805f9b34fb` | Replies |
| `00002b14-0000-1000-8000-00805f9b34fb` | Requests |
| `00002b16-0000-1000-8000-00805f9b34fb` | Copy of the replies |

Read solar and charging: `01 04 31 00 00 08 ff 30`

Load on: `01 05 00 02 ff 00 2d fa`. Load off: `01 05 00 02 00 00 6c 0a`. Both work only in manual load mode.

**Traps.** Ask for a larger MTU, or 8-register replies lose their last byte. 32-bit values have the low word first. Some replies have equal lengths, so send one request at a time.

!!! warning "The load switch is real power"
    Turning the load on can start a pump or heater.

## Initial Setup

None for local use. **Factory reset**: a restore switch exists in the maker's wired document. Not tried over Bluetooth.

## References

- [eliasweingaertner/epever-ble](https://github.com/eliasweingaertner/epever-ble)
- [XTRA-N G3 BLE manual](https://www.epever.com/wp-content/uploads/2024/01/XTRA-N-G3-BLE-Manual-EN-V1.6.pdf)
