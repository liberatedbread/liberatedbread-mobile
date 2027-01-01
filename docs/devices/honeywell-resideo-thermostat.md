# Honeywell Home and Resideo Thermostats

> **Status**: Identify-only (untested)
> **Protocol**: BLE for setup, then cloud
> **Manufacturer**: Resideo

## Overview

M5, Lyric and T-series thermostats, the water leak detector, the C1 and C2 cameras
and the L5 water valve. Bluetooth is only for the Wi-Fi setup. Older thermostats
open their own Wi-Fi network for it. Control goes through the Resideo cloud. Some models also have
HomeKit, which works locally.

## Initial Setup

Use the Honeywell Home app. For local control, pick a model with a HomeKit code
and pair it with a HomeKit client.

On an M5 thermostat, hold the Fan button until it glows blue.

**Factory reset**: recorded only for the water leak detector. Push a paper clip into
the reset hole for 15 seconds.

## Protocol Summary

| Device | Advertised service |
|---|---|
| M5 thermostat | `f300` |
| Water leak detector | `b300` |
| C1 and C2 cameras | `c300` |
| L5 water valve | `fd349b5f-8000-0080-0010-000000c30000` |

The leak detector and the cameras use characteristics `b801` to `b853`: networks found
(`b821`), Wi-Fi name (`b822`), password (`b823`) and so on. A key exchange comes
first. We did not read it. The M5 uses only `b835` (write) and `b836` (answers).

Thermostats that show a Wi-Fi name with Lyric or TStat in it take the home Wi-Fi as JSON at
`/wapi/connect` on its own address, given in the spec. The password is encrypted with a key from the thermostat.

## How sure are we?

- **Read in the app's code**: the numbers and the role of each one.
- **Maybe**: what each characteristic allows (read, write, notify).
- **Unknown**: the key exchange, and the messages of the M5 and the L5.

## References

- [Honeywell Home developer site](https://developer.honeywellhome.com/)
- [timmo001/aiolyric](https://github.com/timmo001/aiolyric)
- [Home Assistant: Honeywell Lyric](https://www.home-assistant.io/integrations/lyric/)

See `device-specs/devices/honeywell-resideo-thermostat.yaml` for the full spec.
