# Micro-Air EasyTouch RV Thermostats

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Micro-Air
> **Manufacturer Status**: Active

## Overview

Thermostats for RV roof air conditioners. The Bluetooth models take JSON messages. An older Wi-Fi model answers plain HTTP.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

1. Connect and write the account password to dd01.
2. Write get_status to ee01 and read the answer from ff01.

## Pairing

No Bluetooth pairing was found. The password goes to its own characteristic.

## Protocol Summary

JSON in, JSON out. Example: `{"Type":"Change","Zone":0,"Changes":{"zone":0,"power":1,"mode":2}}` starts cooling.

| Service | Characteristic | Use |
|---|---|---|
| `00ff` | `dd01` | Password |
| `00ff` | `ee01` | Requests |
| `00ff` | `ff01` | Answers |
| `00ff` | `bb01` | Status |

| Command | Sent | What it does |
|---|---|---|
| `sign_in` | `<password>` | Send the password. |
| `get_status` | `{"Type":"Get Status","Zone":0,"TM":0}` | Ask for the status. |
| `power_off` | `{"Type":"Change","Zone":0,"Changes":{"zone":0,"power":0}}` | Off. |
| `power_on` | `{"Type":"Change","Zone":0,"Changes":{"zone":0,"power":1}}` | On. |
| `mode_fan` | `{"Type":"Change","Zone":0,"Changes":{"zone":0,"power":1,"mode":1}}` | Fan only. |
| `mode_cool` | `{"Type":"Change","Zone":0,"Changes":{"zone":0,"power":1,"mode":2}}` | Cooling. |
| `mode_heat` | `{"Type":"Change","Zone":0,"Changes":{"zone":0,"power":1,"mode":4}}` | Heating. |
| `mode_dry` | `{"Type":"Change","Zone":0,"Changes":{"zone":0,"power":1,"mode":6}}` | Dry. |
| `mode_auto` | `{"Type":"Change","Zone":0,"Changes":{"zone":0,"power":1,"mode":11}}` | Auto. |
| `set_cool_setpoint` | `{"Type":"Change","Zone":0,"Changes":{"zone":0,"cool_sp":<temperature>}}` | Cooling target. |
| `set_heat_setpoint` | `{"Type":"Change","Zone":0,"Changes":{"zone":0,"heat_sp":<temperature>}}` | Heating target. |
| `reboot` | `{"Type":"Reboot","Zone":0}` | Restart the thermostat. **Advanced.** |

## How sure are we?

Good for the Bluetooth models: open clients run on them. The Wi-Fi model is from the old app and one open client.

Not known yet:

- When the e-mail field is required.
- Meaning of the other list positions.

See `device-specs/devices/microair-easytouch.yaml` for the full spec.
