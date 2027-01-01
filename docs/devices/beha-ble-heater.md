# Beha Bluetooth panel heaters

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Beha
> **Manufacturer Status**: Active

## Overview

Electric panel heaters with Bluetooth control: the PB, LB, PGB and LGB ranges. A heater holds one
fixed temperature or follows a weekly program.

Keep the heater clear of cloth and furniture before you turn it up from a distance.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Broadcast in pairing mode | Text `Beha bonding` under company `0x0000` |
| Confidence | medium (not tried by this project) |

Hold the button for 3 seconds until the blue light blinks, then pair. Holding it for 10 seconds
erases the program and resets the heater.

## Pairing

Required. The manual mentions no code.

## Protocol Summary

| Characteristic | Use | Format |
|---|---|---|
| `00002622-0000-1000-8000-00805f9b34fb` | Fixed temperature | 32-bit float, low byte first, °C |
| `0000d749-0000-1000-8000-00805f9b34fb` | Mode | One byte: 1 week program, 2 fixed temperature |
| `0000defc-0000-1000-8000-00805f9b34fb` | Room temperature | 32-bit float, low byte first, °C |
| `0000cb70-0000-1000-8000-00805f9b34fb` | Clock | Standard current time |

The week program has one characteristic per day in service `0000af54-0000-1000-8000-00805f9b34fb`.
Each holds four entries: start minute (16 bits) and temperature (32-bit float). The first entry
always starts at midnight.

See `device-specs/devices/beha-ble-heater.yaml` for the full spec.

## How sure are we?

The number formats and limits are clear in the vendor's app, and so are the two mode numbers. What a
heater advertises once it is paired is not known.

## References

- [Beha app and heater manual](https://www.beha.no/wp-content/uploads/2024/01/Manual-PV-LV-HX-Beha-APP.pdf)
- [beha-bluetooth-heater-notes](https://github.com/RockPaperPencil/beha-bluetooth-heater-notes)
