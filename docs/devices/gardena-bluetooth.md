# Gardena Bluetooth Watering Devices

> **Status**: Spec Available (unverified)
> **Protocol**: BLE
> **Manufacturer**: GARDENA GmbH (Husqvarna Group)
> **Manufacturer Status**: Active

## Overview

Battery water timers, in-ground valves, garden pumps and the Aqua Contours
sprinkler. A phone controls them directly, with no hub or account. Mowers and
the Gardena smart system are not covered.

There are several layouts on one family of UUIDs, so read the model first.

| Devices | Main service |
|---------|--------------|
| Older, one valve (such as 01889-20) | `98bd0f10-0b0e-421a-84e5-ddbf75dc6de4` |
| Newer, one or two valves (19033, 19034, 19050) | `98bda000-…` and `98bda100-…` |
| Pumps | `98bd0100-…`, with other meanings than on newer valves |
| Aqua Contours | `98bd0a10-…` and `98bd0d10-…` |

**These commands turn on real water.** The valve closes by itself when its time
ends.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No network; pairing mode on first connect |
| Method | `ble_direct` |
| Advertised | Service `98bd0001-…` (older) or company id `0x0426` with a model record |
| Passphrase protection | not_applicable |
| Confidence | medium |

1. Take the battery out and put it back. Pairing mode lasts 3 minutes and the
   LED flashes blue.
2. Close the Gardena app on every phone nearby.
3. Connect, read the PnP id, and see which services exist.

**Factory reset, 01889-20**: take out the battery, then hold the Man. button
while putting it back and for about 10 seconds. **Models with three LEDs**: hold
the manual button for up to 15 seconds until all three flash.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `just_works` (inferred) |
| Bonding | `required` |
| Confidence | medium |

Two sources disagree on how many clients a device remembers. The open library
says one. Home Assistant's page says up to ten.

## Protocol Summary

Numbers are little-endian. There is no header, checksum or cipher. Clocks count
seconds since 1970 in local time.

**Older valve**

| Characteristic | Use |
|----------------|-----|
| `98bd0f11` | Valve open, read |
| `98bd0f13` | Seconds left. Write seconds to open, 0 to close |
| `98bd0f14` | Time used by the button |
| `98bd0c10` and up | Five weekly schedules |

**Newer valve 1** (valve 2 is `98bda1xx`)

| Characteristic | Use |
|----------------|-----|
| `98bda008` | 0 closed, 1 opening, 2 open, 3 closing |
| `98bda010` | Seconds left |
| `98bda020` | Start. Text such as `0='10',1='3600'` |
| `98bda021` | Stop. Text `0='10'` |
| `98bdd000` and up | Six weekly schedules |

## How sure are we?

**Well supported.** The older valve, battery, soil sensor and rain pause: the
library runs in Home Assistant. The newer start and stop text: the vendor app and
the library agree, and one author reports it working on a G-19033-20.

**Maybe.**

- No source says that the 01889-20 uses the older layout. It probably does.
- The source number in a start command is 10 in the app and 18 in one fork.
- Seasonal adjust on older devices is days in one source and percent in another.
- Flow on Aqua Contours is liters per hour in the app and per minute in Home
  Assistant.
- Valve numbers and sunrise or sunset references in the newer schedules are not
  known.
- Pump pressure, flow and time units are not known, so they stay raw.

Nothing here has been run against a device by this project.

See `device-specs/devices/gardena-bluetooth.yaml` for the full spec.

## References

- [elupus/gardena-bluetooth](https://github.com/elupus/gardena-bluetooth/tree/eb448754d1736f94be508cf7eb509b0943133810)
- [maxritter/gardena-bluetooth-smart-water-control](https://github.com/maxritter/gardena-bluetooth-smart-water-control)
- [Home Assistant Gardena Bluetooth integration](https://www.home-assistant.io/integrations/gardena_bluetooth/)
- [GARDENA 01889-20 manual (PDF)](https://cdn-reichelt.de/documents/datenblatt/R800/GARDENA_01889-20_ANL-MULTI.pdf)
