# Maytronics Dolphin Pool Robots (first MyDolphin app)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Maytronics
> **Manufacturer Status**: Active

## Overview

Older pool robots with Bluetooth in the power supply, used with the first MyDolphin app. They start, stop and take a cycle length without any cloud.

!!! warning "Safety"
    These commands start a pool robot with brushes and a mains power supply at the poolside. Keep people out of the water while it runs. Do not run it out of the water. Follow the maker's rules for the power supply.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

Frame: `ab <command> <v1> <v2> 00...00 <crc>`, 19 bytes.

| Service | Characteristic | Use |
|---|---|---|
| `fff0` | `fff8` | Commands |
| `fff0` | `fff9` | Settings |
| `fff0` | `fffa` | Settings reply |
| `fff0` | `fffc` | Status |
| `fff0` | `fffd` | Internal |

| Command | Sent | What it does |
|---|---|---|
| `start` | `ab 07 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 a0` | Start cleaning. **Advanced.** |
| `stop` | `ab 06 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 50` | Switch the robot off. |
| `leave_manual_drive` | `ab 04 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 68` | Leave manual driving. |
| `return_home` | `ab 08 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 f8` | Come to the wall for pickup. **Advanced.** |
| `ping` | `ab 0f 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 40` | Check the link. |
| `leds_on` | `ab 10 01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 10` | Lights on. **Guess.** |
| `leds_off` | `ab 10 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Lights off. **Guess.** |
| `reset_faults` | `ab 05 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 98` | Clear the stored faults. **Advanced.** |
| `reset_filter` | `ab 0a 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 c0` | Reset the filter reminder. **Advanced.** |
| `restart` | `ab 09 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 08` | Restart the controller. **Advanced.** |

To read the status, write `ab 01 <crc>` to `fffc`. In the 12-byte answer, byte 2 is an error number
(0 for none) and byte 4 the state: 0 at work, 1 finished, 2 fault.

## How sure are we?

Start and stop agree between open clients. The light values are a guess.

Not known yet:

- Meaning of the error numbers on fffc.
- Light values.
- Contents of fffd.

See `device-specs/devices/maytronics-dolphin-legacy.yaml` for the full spec.
