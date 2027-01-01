# Edimax SP-1101W and SP-2101W smart plugs

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Edimax
> **Manufacturer Status**: Active

## Overview

Two Wi-Fi plugs from about 2014. The SP-2101W also measures power. Both take XML commands on TCP port 10000, with no account.

## Hardware

| Property | Value |
|---|---|
| Radio | Wi-Fi 2.4 GHz |
| Web server | lighttpd 1.4.31 on port 10000 |
| MAC prefix | 74:da:38 (all Edimax products) |
| Port | 10000 |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `softap_http` |
| Passphrase protection | unknown |
| Confidence | medium |

2.4 GHz Wi-Fi.

1. Plug it in and wait until the network light flashes slowly in red.
2. Follow the app to give the plug your Wi-Fi name and password. Expect: The network light is green.

**Factory reset**: Goes back to factory settings.

1. Hold the reset button for about 10 seconds, until the network light flashes quickly in red.

**New phone or network**: Reset the plug and set it up again.

## Pairing

There is no pairing. Every request carries the user name admin and the plug's password. Firmware from 2.04 (SP-1101W) and 2.08 (SP-2101W) asks for HTTP digest login instead of basic.

## Protocol Summary

| Method | Path | What it does |
|---|---|---|
| POST | `/smartplug.cgi` | One XML document asks for values (CMD id get) or sets them (CMD id setup). |

| Command | XML inside the CMD tag |
|---|---|
| `turn_on` | `<Device.System.Power.State>ON</Device.System.Power.State>` |
| `turn_off` | `<Device.System.Power.State>OFF</Device.System.Power.State>` |
| `get_state` | `<Device.System.Power.State/>` |
| `get_power` | `<NOW_POWER/>` |
| `get_info` | `<SYSTEM_INFO><Run.Cus/><Run.Model/><Run.FW.Version/><Run.LAN.Client.MAC.Address/></SYSTEM_INFO>` |
| `get_schedule` | `<SCHEDULE></SCHEDULE>` |
| `get_time` | `<Device.System.Time></Device.System.Time><SYSTEM_INFO><Device.System.TimeZone.Zone></Device.System.TimeZone.Zone><Device.System.TimeZone.Daylight.Enable></Device.System.TimeZone.Daylight.Enable></SYSTEM_INFO>` |

See `device-specs/devices/edimax-smart-plug.yaml` for every field.

## How sure are we?

Well supported:

- Reading the state and the clock, and the search answer. They are in recordings of real plugs.
- Switching. Two open clients agree.

Maybes:

- The units of power and energy.
- Later firmware and the V2 hardware. They may not answer.

Still unknown:

- How the app hands over the Wi-Fi password.
- The last four header bytes in the search answer.

## References

- [mwittig/edimax-smartplug](https://github.com/mwittig/edimax-smartplug)
- [rkabadi/pyedimax](https://github.com/rkabadi/pyedimax)
