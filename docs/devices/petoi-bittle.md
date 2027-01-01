# Petoi Bittle, Nybble and Cub robots

> **Status**: Spec available (untested)
> **Protocol**: BLE + WiFi
> **Manufacturer**: Petoi
> **Manufacturer Status**: Active

## Overview

Small walking robots with open firmware. They take short text commands over Bluetooth, USB or Wi-Fi. The maker publishes both the commands and the firmware. The facts here are for the BiBoard (ESP32) generation.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: Send the one-letter command `!`. The robot forgets its name and settings and sets itself up again.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | **Serial port** | |
| `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | Command in | write, write_without_response |
| `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | Answer out | notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `rest` | `64` | Sit down and switch the motors off. |
| `stand` | `6b 62 61 6c 61 6e 63 65` | Stand in balance. **Advanced.** |
| `sit` | `6b 73 69 74` | Sit. **Advanced.** |
| `walk_forward` | `6b 77 6b 46` | Walk forward. **Advanced.** |
| `pause` | `70` | Pause or resume the motion. Pausing switches the motors off. |
| `battery` | `50` | Ask for the battery voltage. The answer is text. |
| `balance_off` | `67 62` | Switch balancing off. |
| `balance_on` | `67 42` | Switch balancing on. |
| `joint_angles` | `6a` | List all joint angles. |
| `info` | `3f` | Ask for the firmware information. |
| `meow` | `75` | Make a sound. |
| `random` | `7a` | Switch random behaviour on or off. **Advanced.** |
| `calibrate` | `63` | Start joint calibration. **Advanced.** |
| `save_calibration` | `73` | Save the calibration. **Advanced.** |
| `reset` | `21` | Factory reset and restart. **Advanced.** |

The full machine-readable spec is `device-specs/devices/petoi-bittle.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- Names, services, commands and the web socket, from firmware by the maker.

**Not known**:

- The services of the older plug-in Bluetooth module.
- Whether the web socket is on in every firmware.

## References

- [Serial protocol](https://docs.petoi.com/apis/serial-protocol)
- [Serial commands](https://docs.petoi.com/arduino-ide/serial-commands)
- [OpenCatEsp32 firmware](https://github.com/PetoiCamp/OpenCatEsp32-Quadruped-Robot)
- [App guide](https://docs.petoi.com/app-guide)
