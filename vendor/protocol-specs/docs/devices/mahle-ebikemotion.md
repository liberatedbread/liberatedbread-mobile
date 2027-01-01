# Mahle ebikemotion X35 and X20 E-bike Drives

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Mahle (ebikemotion)
> **Manufacturer Status**: Active

## Overview

Hub motor drives found on many light road and gravel e-bikes. Over Bluetooth they report battery, motor and trip data and accept an assist level.

!!! warning "Safety"
    Changing the assist level changes how a bike pulls. Do it while standing still. Raising assist beyond the local limit can make the bike illegal on the road.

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

Text messages start with `$` and end with `#@`. The bike sends battery, motor and bike messages by itself. Ask for the version first, because the scales and the bike message differ between versions. On version 200 the top bit of the battery percentage means charging.

| Service | Characteristic | Use |
|---|---|---|
| `ffe0` | `ffe2` | Requests |
| `ffe0` | `ffd1` | Messages |
| `ffe0` | `ffe1` | Second notify channel |
| `180d` | | Heart rate |
| `fe59` | | Firmware update |

| Command | Sent | What it does |
|---|---|---|
| `get_protocol_version` | `$S$P#@` | Ask which message version the bike speaks. |
| `get_frame_number` | `$S$V#@` | Ask for the frame number. |
| `diagnosis_start` | `$D$I#@` | Start a diagnosis session. |
| `diagnosis_end` | `$D$E#@` | End the diagnosis session. |
| `calibrate` | `$I$C#S#@` | Calibrate the sensor. **Advanced.** |
| `reset_trip` | `$M$R#@` | Reset the trip. Versions 100 and 102. **Advanced.** |
| `get_power_source` | `$B$P#?#@` | Ask which battery is in use. Version 102. |
| `use_internal_battery` | `$B$R#I#@` | Use the inner battery. Version 102. |
| `use_external_battery` | `$B$R#E#@` | Use the range extender. Version 102. |
| `get_map_global` | `$M$G#R#@` | Ask for the motor map. Version 200. |
| `set_assist_level` | `$M$A#<level>#@` | Set the assist level. **Advanced.** |
| `set_clock` | `$S$T#<time>#@` | Set the clock. |
| `read_unit` | `$D$R#<unit>#@` | Read one unit in a diagnosis session. |

## How sure are we?

Fairly sure of the messages: the app and an open client agree. Scales differ per version, so check one value against the bike display.

Not known yet:

- The advertised name.
- The last bytes of the bike message.

See `device-specs/devices/mahle-ebikemotion.yaml` for the full spec.
