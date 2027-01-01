# Maytronics Dolphin Pool Robots (MyDolphin Plus)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Maytronics
> **Manufacturer Status**: Active

## Overview

Pool cleaning robots whose power supply talks to the MyDolphin Plus app. Bluetooth starts and stops a clean and sets the mode and length without the cloud.
On most models the phone hosts a service and the robot takes its requests from there. A client that can only connect and write is not enough.

!!! warning "Safety"
    These commands start a pool robot with brushes and a mains power supply at the poolside. Keep people out of the water while it runs. Do not run it out of the water. Follow the maker's rules for the power supply.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Host the service `fd5abba0-3935-11e5-85a6-0002a5d5c51b` on the client, connect, and turn on notifications.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

Example: `ab 03 ff f8 06 00 00 02 ab` starts the robot. The last two bytes are the sum of all others.

| Service | Characteristic | Use |
|---|---|---|
| `fd5abba0-3935-11e5-85a6-0002a5d5c51b` on the robot | `fd5abba1-3935-11e5-85a6-0002a5d5c51b` | Replies (notify only) |
| `fd5abba0-3935-11e5-85a6-0002a5d5c51b` on the phone | `fd5abba1-3935-11e5-85a6-0002a5d5c51b` | Requests, sent as notifications |
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | Requests |
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | Replies |
| `fd5abca0-3935-11e5-85a6-0002a5d5c51b` | `fd5abca1-3935-11e5-85a6-0002a5d5c51b` | Requests |
| `fd5abca0-3935-11e5-85a6-0002a5d5c51b` | `fd5abca2-3935-11e5-85a6-0002a5d5c51b` | Replies |

On the robot link a request is text: `03:` and the frame as hex digits, such as `03:ab03fff806000002ab`.
On the Nordic service it is plain bytes. The vendor app uses the two Nordic characteristics the other way round,
so look at their properties first. The battery models have another frame.

| Command | Sent | What it does |
|---|---|---|
| `start` | `ab 03 ff f8 06 00 00 02 ab` | Start cleaning. **Advanced.** |
| `stop` | `ab 03 ff f8 05 00 00 02 aa` | Stop cleaning. |
| `get_status` | `ab 03 ff f8 07 00 00 02 ac` | Ask for the status. |
| `get_temperature` | `ab 03 ff f8 09 00 00 02 ae` | Ask for the water temperature. |
| `leave_manual_drive` | `ab 03 ff f7 04 00 00 02 a8` | Leave manual driving. |
| `reset_filter` | `ab 03 ff f7 0a 00 00 02 ae` | Reset the filter reminder. **Advanced.** |
| `mode_regular` | `ab 03 ff e9 03 00 01 01 02 9b` | Cleaning mode: regular. It starts at once. **Advanced.** |
| `mode_fast` | `ab 03 ff e9 03 00 01 02 02 9c` | Cleaning mode: fast. It starts at once. **Advanced.** |
| `mode_floor` | `ab 03 ff e9 03 00 01 04 02 9e` | Cleaning mode: floor. It starts at once. **Advanced.** |
| `mode_waterline` | `ab 03 ff e9 03 00 01 05 02 9f` | Cleaning mode: waterline. It starts at once. **Advanced.** |
| `mode_ultra` | `ab 03 ff e9 03 00 01 06 02 a0` | Cleaning mode: ultra. It starts at once. **Advanced.** |
| `mode_wall` | `ab 03 ff e9 03 00 01 08 02 a2` | Cleaning mode: wall. It starts at once. **Advanced.** |
| `mode_stairs` | `ab 03 ff e9 03 00 01 0f 02 a9` | Cleaning mode: stairs. It starts at once. **Advanced.** |
| `cycle_60_minutes` | `ab 03 ff e9 01 00 02 00 3c 02 d5` | Cycle length 60 minutes. |
| `cycle_90_minutes` | `ab 03 ff e9 01 00 02 00 5a 02 f3` | Cycle length 90 minutes. |
| `cycle_120_minutes` | `ab 03 ff e9 01 00 02 00 78 03 11` | Cycle length 120 minutes. |
| `cycle_150_minutes` | `ab 03 ff e9 01 00 02 00 96 03 2f` | Cycle length 150 minutes. |
| `cycle_180_minutes` | `ab 03 ff e9 01 00 02 00 b4 03 4d` | Cycle length 180 minutes. |

## How sure are we?

Good for the frames and for the hosted service, which the vendor app and an open client both use. Less sure for the Nordic service. Battery models are less sure.

Not known yet:

- Which models use which of the three services.
- Scale of the water temperature.
- Which way round the Nordic characteristics are.

See `device-specs/devices/maytronics-dolphin-plus.yaml` for the full spec.
