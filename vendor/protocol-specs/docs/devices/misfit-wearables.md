# Misfit Shine, Flash, Ray and Phase

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Misfit (Fossil)
> **Manufacturer Status**: Shutdown

## Overview

Activity trackers whose cloud is gone. A client can set the clock and read battery and points straight from the tracker.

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

Two bytes ask or set a subject: `01 08` asks for the battery.

| Service | Characteristic | Use |
|---|---|---|
| `3dda0001-957f-7d4a-34a6-74696673696d` | `3dda0002-957f-7d4a-34a6-74696673696d` | Commands and answers |
| `3dda0001-957f-7d4a-34a6-74696673696d` | `3dda0003-957f-7d4a-34a6-74696673696d` | File control |
| `3dda0001-957f-7d4a-34a6-74696673696d` | `3dda0004-957f-7d4a-34a6-74696673696d` | File data |
| `180a` | | Device information |

| Command | Sent | What it does |
|---|---|---|
| `get_time` | `01 04` | Ask for the clock. |
| `get_goal` | `01 05` | Ask for the goal. |
| `get_points` | `01 06` | Ask for the activity points. |
| `get_battery` | `01 08` | Ask for the battery. |
| `set_time` | `02 04 <seconds> <part> <zone>` | Set the clock. |
| `set_goal` | `02 05 00 <points, 3 bytes>` | Set the daily goal. |
| `show_pair_animation` | `02 f1 05` | Play the pairing lights. |
| `stop_pair_animation` | `02 f1 07` | Stop them. |
| `enter_update_mode` | `02 f1 08` | Enter firmware update mode. **Advanced.** |

Activity files are listed with `05` and read with `01` on `3dda0003`. The data comes on
`3dda0004`. The spec has the packet and header layout, and the alarm and alert commands.

## How sure are we?

The short commands are clear in the app. Nothing was seen on a tracker, and the records inside the activity files are not decoded.

Not known yet:

- The records inside an activity file.
- Scale of the battery answer.

See `device-specs/devices/misfit-wearables.yaml` for the full spec.
