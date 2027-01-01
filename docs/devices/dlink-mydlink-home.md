# D-Link mydlink Home plug, sensors and hub

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: D-Link
> **Manufacturer Status**: Unsupported

## Overview

Wi-Fi devices from about 2014 that share one local interface: the DSP-W215 plug, the DCH-S150 motion sensor, the DCH-S160 water sensor, the DCH-S220 siren and the DCH-G020 hub.

Local control needs only the PIN code. Keep it.

## Hardware

| Property | Value |
|---|---|
| Radio | Wi-Fi 2.4 GHz; the hub also has Z-Wave |
| MAC prefixes | 1c:5f:2b, 90:8d:78, 6c:72:20 (D-Link) |
| Port | 80 |
| mDNS type | `_dhnap._tcp.local.` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `wps` |
| Passphrase protection | unknown |
| Confidence | medium |

Keep the PIN code. It is printed on the device or its card, and it is the password for local control.

**WPS button**

1. Press the WPS button for 1 second. Expect: The light flashes green.
2. Press the WPS button on the router within 120 seconds.

**mydlink Home app**

1. Connect the phone to the device's own Wi-Fi network, and enter the PIN code from the device.

**Factory reset**: Goes back to factory settings.

1. Hold the reset button for about 10 seconds, until the light turns red.

**New phone or network**: Reset and join again.

## Pairing

No pairing. The client logs in with the user Admin (or admin) and the PIN code. The app can replace the PIN with a password during setup.

## Protocol Summary

| Method | Path | What it does |
|---|---|---|
| POST | `/HNAP1/` | All actions. The SOAPAction header names the action. |
| POST | `/my_cgi.cgi` | Body request=create_chklst. The answer is text lines; the line "Meter Watt" has the power. Only for old DSP-W215 firmware. |

| Action | Model | Use |
|---|---|---|
| `SetSocketSettings` | DSP-W215 | On and off |
| `GetSocketSettings` | DSP-W215 | State |
| `GetCurrentPowerConsumption` | DSP-W215 | Watts |
| `GetCurrentTemperature` | DSP-W215 | Degrees Celsius |
| `GetWaterDetectorState` | DCH-S160 | Water or not |
| `GetLatestDetection` | DCH-S150, DCH-S160 | Time of the last event |

Every request carries a signature made from the PIN. The steps and a test vector are in `protocol_details`.

See `device-specs/devices/dlink-mydlink-home.yaml` for every field.

## How sure are we?

Well supported:

- The announcements and the login. They are in public recordings.
- Plug, motion and water commands. Two open clients use them.

Maybes:

- The unit of total energy.
- Restart and factory reset. We only saw their names.
- The same reset button step on every model.

Still unknown:

- The siren commands.
- The hub commands for Z-Wave devices.
- How the app sends the Wi-Fi password to the device.

## References

- [LinuxChristian/pyW215](https://github.com/LinuxChristian/pyW215)
- [postlund/dlink_hnap](https://github.com/postlund/dlink_hnap)
