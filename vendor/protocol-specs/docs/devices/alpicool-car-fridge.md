# Alpicool and Flex car fridges

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Alpicool
> **Manufacturer Status**: Active

## Overview

A family of 12-volt fridges sold as Alpicool, Flex, Brass Monkey, Vevor and others. They share one app family and one Bluetooth protocol.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Turn the fridge on.
2. Connect and subscribe to 1236.
3. Write fe fe 03 01 02 00 to 1235.

Anyone in range can connect. Only one client at a time.

## Pairing

No pairing and no PIN. Anyone in range can change the temperature.

## Protocol Summary

`fe fe`, length, command, data, checksum. The length counts everything after it. The checksum is the
sum of all earlier bytes, high byte first.

| Command | Use |
|---|---|
| `00` | Ask the owner to confirm on the fridge |
| `01` | Read the state |
| `02` | Write all settings |
| `04` | Reset the settings |
| `05`, `06` | Set the left or right temperature |

| State byte, after the command | Meaning |
|---|---|
| 0, 1, 2 | Locked, on, eco |
| 3 | Battery cut-off: low, mid, high |
| 4 | Left target |
| 9 | Unit: 0 is °C, 1 is °F |
| 7, 8 | Left hysteresis, start delay in minutes |
| 14 | Left temperature now, -128 if that zone is off |
| 15 | Battery percent, 127 if unknown |
| 16, 17 | Battery volts and tenths |
| 18, 26 | Right target and right temperature, on two-zone models |

## How sure are we?

- **From two open projects:** the messages.
- **From the Flex app:** only the UUIDs, so Flex fridges probably use the same messages.
- Temperatures are in the unit the fridge is set to. Read byte 9 first.

See `device-specs/devices/alpicool-car-fridge.yaml` for the full spec.
