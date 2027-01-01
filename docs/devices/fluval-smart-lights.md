# Fluval lights (FluvalSmart app)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Fluval (Hagen)
> **Manufacturer Status**: Active

## Overview

These aquarium lights work over Bluetooth with no account. The bytes on the air are lightly scrambled. The ready-made commands in the spec are already scrambled, so you can send them as they are.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE |
| Channels | 4 or 5, by model |

## Finding it

The light advertises service `1000`, which is not its own. Its manufacturer data holds the product number as four text digits, such as `0141`. That is the better sign.

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

No account or login was seen on the Bluetooth side.

1. Close the vendor app on every phone nearby.
2. Scan for the device and connect.
3. Turn on notifications.
4. Read characteristic 1004 once. The open client does this to wake the light before each write.
5. Send read_all. Expect: A reply that starts with 68 05 after decoding.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

No pairing step was seen in the code we read. It may still happen on a real device.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Light control `00001000-0000-1000-8000-00805f9b34fb` | `00001001-0000-1000-8000-00805f9b34fb` | write_without_response | Command |
| Light control `00001000-0000-1000-8000-00805f9b34fb` | `00001002-0000-1000-8000-00805f9b34fb` | notify | Reply |
| Light control `00001000-0000-1000-8000-00805f9b34fb` | `00001003-0000-1000-8000-00805f9b34fb` | read | Unknown |
| Light control `00001000-0000-1000-8000-00805f9b34fb` | `00001004-0000-1000-8000-00805f9b34fb` | read | Wake-up read |
| Light control `00001000-0000-1000-8000-00805f9b34fb` | `00001005-0000-1000-8000-00805f9b34fb` | read, write | Product register |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `on` | `54 51 5a 66 0d 0f 64` | Turn the light on. | reported |
| `off` | `54 51 5a 66 0d 0e 65` | Turn the light off. | reported |
| `mode_manual` | `54 51 5a 66 0c 0e 64` | Manual mode. | reported |
| `mode_auto` | `54 51 5a 66 0c 0f 65` | Automatic day and night mode. | reported |
| `mode_pro` | `54 51 5a 66 0c 0c 66` | Pro mode, with its own list of points. | reported |
| `read_all` | `54 50 5a 66 0b 63` | Ask for mode, state and levels. The answer comes as notifications. | reported |
| `read_clock` | `54 50 5a 66 03 6b` | Ask for the clock. | reported |
| `find` | `54 50 5a 66 01 69` | Make the light blink, so you can see which one it is. | reported |
| `stop_preview` | `54 50 5a 66 02 6a` | End the preview of a schedule. | reported |
| `save_preset_1` | `54 51 5a 66 08 0e 60` | Store the present levels as preset 1. This replaces what was stored there. | reported |
| `save_preset_2` | `54 51 5a 66 08 0f 61` | Store the present levels as preset 2. This replaces what was stored there. | reported |
| `save_preset_3` | `54 51 5a 66 08 0c 62` | Store the present levels as preset 3. This replaces what was stored there. | reported |
| `save_preset_4` | `54 51 5a 66 08 0d 63` | Store the present levels as preset 4. This replaces what was stored there. | reported |
| `effect_thunder_1` | `54 51 5a 66 04 0f 6d` | Start the effect thunder 1. | reported |
| `effect_thunder_2` | `54 51 5a 66 04 0c 6e` | Start the effect thunder 2. | reported |
| `effect_thunder_3` | `54 51 5a 66 04 0d 6f` | Start the effect thunder 3. | reported |
| `effect_all_colors` | `54 51 5a 66 04 0a 68` | Start the effect all colors. | reported |
| `effect_cloud_1` | `54 51 5a 66 04 0b 69` | Start the effect cloud 1. | reported |
| `effect_cloud_2` | `54 51 5a 66 04 08 6a` | Start the effect cloud 2. | reported |
| `effect_cloud_3` | `54 51 5a 66 04 09 6b` | Start the effect cloud 3. | reported |
| `effect_cloud_4` | `54 51 5a 66 04 06 64` | Start the effect cloud 4. | reported |
| `effect_moon_1` | `54 51 5a 66 04 07 65` | Start the effect moon 1. | reported |
| `effect_moon_2` | `54 51 5a 66 04 04 66` | Start the effect moon 2. | reported |
| `effect_moon_3` | `54 51 5a 66 04 05 67` | Start the effect moon 3. | reported |
| `effect_sunrise_sunset` | `54 51 5a 66 04 02 60` | Start the effect sunrise sunset. | reported |
| `effect_pause` | `54 51 5a 66 04 03 61` | Pause the running effect. | reported |

Plain frames start with 68 and end with an XOR byte. Before sending, each piece gets a 3-byte head and every byte is XORed with 0e. See `protocol_details` for levels, clock and schedules.

See `device-specs/devices/fluval-smart-lights.yaml` for every field.

## How sure are we?

Well supported:

- On, off and the three modes. The app and an open client agree.
- The scrambling, in both directions.

Maybes:

- Five channels on models not in the list.
- The use of characteristics 1003 and 1005.

Still unknown:

- The use of characteristic 1003.
- How to reset a light.

## References

- [fluvalble](https://github.com/mrzottel/fluvalble)
