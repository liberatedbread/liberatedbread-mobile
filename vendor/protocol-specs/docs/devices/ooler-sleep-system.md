# OOLER Sleep System

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Kryo (ChiliSleep, now Sleepme)
> **Manufacturer Status**: Active

## Overview

A bedside unit that heats or cools a mattress pad with water. Bluetooth sets power, pump mode
and temperature, starts cleaning, and holds a weekly schedule.

> **Warning:** it heats a bed while someone sleeps. Warm water against skin for hours can burn.
> What the unit does when Bluetooth drops is not known, so send off and read it back.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

Look for a name starting with `OOLER-`. Fill the unit and close the vendor's app first.

## Pairing

Not known. The open-source client does not pair.

## Protocol Summary

Each value is one byte.

| Characteristic | Value |
|---|---|
| `7a2623ff` power | 0 off, 1 on |
| `cafe2421` pump mode | 0 Silent, 1 Regular, 2 Boost |
| `6aa46711` set temperature | Always °F: 55 to 115, 45 for LO, 120 for HI |
| `e8ebded3` water temperature | In the display's unit |
| `2c988613` display unit | 0 °F, 1 °C |
| `8db5b9db` water level | 1, 50 or 100 percent |
| `e9bf509a` cleaning | 0 off, 1 on |

The unit ignores writes while it is off. Turn it on, then send the mode and temperature.

See `device-specs/devices/ooler-sleep-system.yaml` for the full spec.

## References

- [ooler_ble_client](https://github.com/PostLogical/ooler_ble_client)
- [Vendor's connection steps](https://help.sleep.me/ooler-app/connecting-your-ooler-to-your-smartphone)
