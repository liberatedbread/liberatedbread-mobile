# Galcon GL6100BT

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Galcon
> **Manufacturer Status**: Active

## Overview

The GL6100BT is a battery irrigation controller. It works over Bluetooth with no account and no internet.

You can open and close zones, pause watering for rain, scale the watering times, and read or write each zone's schedule.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE |
| Zones | 4 on the tested DC4 model |
| Power | 9 V battery; an 18 V input also exists |
| Bluetooth name | `GL6100…` |
| Advertised service | `20900100-bdee-493a-aa74-a8137c9d43f0` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

The open client was used on a controller that had been paired with the vendor app first. Whether that step is needed is not known.

1. Close the Galcon app on every phone nearby.
2. Scan for a name that starts with GL6100, and connect.
3. Turn on notifications for the schedule and status characteristics, then write 02 00 to the session characteristic. Expect: A 20-byte status that is not all zeros.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

A 4-digit PIN can be written as four raw digits. Control worked without it on the tested unit, once the vendor app had paired.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Irrigation control `20900100-bdee-493a-aa74-a8137c9d43f0` | `20900101-bdee-493a-aa74-a8137c9d43f0` | read, write, write_without_response, notify | Schedule of the selected zone |
| Irrigation control `20900100-bdee-493a-aa74-a8137c9d43f0` | `20900102-bdee-493a-aa74-a8137c9d43f0` | read, notify | Status |
| Irrigation control `20900100-bdee-493a-aa74-a8137c9d43f0` | `20900103-bdee-493a-aa74-a8137c9d43f0` | read, write, write_without_response | Valves and device settings |
| Irrigation control `20900100-bdee-493a-aa74-a8137c9d43f0` | `20900104-bdee-493a-aa74-a8137c9d43f0` | read, write, write_without_response | Clock |
| Irrigation control `20900100-bdee-493a-aa74-a8137c9d43f0` | `20900105-bdee-493a-aa74-a8137c9d43f0` | read, write, write_without_response | PIN |
| Irrigation control `20900100-bdee-493a-aa74-a8137c9d43f0` | `20900106-bdee-493a-aa74-a8137c9d43f0` | read, write, write_without_response | Session and zone select |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `open_zone_1_30_min` | `00 81 00 00 1e 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Open zone 1. It closes by itself after 30 minutes. | reported |
| `close_zone_1` | `01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Close zone 1. | reported |
| `open_zone_2_30_min` | `00 82 00 00 1e 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Open zone 2. It closes by itself after 30 minutes. | reported |
| `close_zone_2` | `02 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Close zone 2. | reported |
| `open_zone_3_30_min` | `00 83 00 00 1e 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Open zone 3. It closes by itself after 30 minutes. | reported |
| `close_zone_3` | `03 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Close zone 3. | reported |
| `open_zone_4_30_min` | `00 84 00 00 1e 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Open zone 4. It closes by itself after 30 minutes. | reported |
| `close_zone_4` | `04 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Close zone 4. | reported |
| `open_zone` | `00 {zone} 00 {hours} {minutes} {seconds} 00 00 00 00 00 00 00 00 00 00 00 00 00 00` | Open any zone for a chosen time. | reported |
| `rain_off` | `00 00 01 00 00 00 {days} 00 00 00 00 00 00 00 00 00 00 00 00 00` | Pause the watering programs for some days. 0 ends the pause. | reported |
| `seasonal_adjustment` | `00 00 02 00 00 00 00 {percent} 00 00 00 00 00 00 00 00 00 00 00 00` | Scale every programmed watering time. 100 is normal. | reported |
| `send_pin` | `{d1} {d2} {d3} {d4}` | Send the PIN. | reported, advanced |
| `poll_status` | `02 00` | Ask for a fresh status. Also the safe way to start a session. | reported |
| `select_schedule` | `01 {zone}` | Choose the zone whose schedule is read next. | reported |

See `device-specs/devices/galcon-gl6100bt.yaml` for every field.

## How sure are we?

Well supported:

- Opening and closing zones 1 to 4, rain pause and seasonal adjustment. The open project tested them on a real controller.
- The schedule layout for four start times, and the two repeat modes.

Maybes:

- Which time belongs to which zone when two are open. The vendor app and the Python client differ. We follow the app.
- The accessory flags in byte 9, and the low-battery limits.
- If a PIN is ever needed.

Still unknown:

- Zones above 4. The valve-count code allows up to 12, but only 1 to 4 were tried.
- Schedule bytes 15 to 19. Copy them unchanged.
- How to reset the controller.

## References

- [nightime7/py-galcon-bt-control](https://github.com/nightime7/py-galcon-bt-control)
- [ItayKravitz/galcon-6100bt-esphome](https://github.com/ItayKravitz/galcon-6100bt-esphome)
