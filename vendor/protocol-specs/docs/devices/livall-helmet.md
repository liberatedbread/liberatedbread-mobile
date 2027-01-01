# LIVALL smart helmets and handlebar remote

> **Status**: Spec Available (untested)
> **Protocol**: BLE / Bluetooth audio
> **Manufacturer**: LIVALL
> **Manufacturer Status**: Active

## Overview

Bike and ski helmets with lights and a fall sensor, and the small BR80 remote for the handlebar.
Lights and settings use short frames over Bluetooth Low Energy.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: Only the BH60 leaflet has steps. Hold the button that it shows until the outline light turns white, and wait about 20 seconds.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The manuals pair the sound part in the phone's settings. Nothing in the apps asks for a bond before the 55 aa commands, but this was not tried.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000a1a0-0000-1000-8000-00805f9b34fb` | Helmet | service |
| `0000a1a3-0000-1000-8000-00805f9b34fb` | Commands | write, notify |
| `0000a1a4-0000-1000-8000-00805f9b34fb` | Answers and events | notify |
| `0000a2a0-0000-1000-8000-00805f9b34fb` | Handlebar remote BR80 | service |
| `0000a2a3-0000-1000-8000-00805f9b34fb` | Commands | write |
| `0000a2a4-0000-1000-8000-00805f9b34fb` | Keys | notify |
| `0000a3a0-0000-1000-8000-00805f9b34fb` | Ski helmet | service |
| `0000a3a3-0000-1000-8000-00805f9b34fb` | Commands | write |
| `0000a3a4-0000-1000-8000-00805f9b34fb` | Answers and events | notify |
| `0000a7a0-0000-1000-8000-00805f9b34fb` | LTS21 earphones | service |
| `0000a7a3-0000-1000-8000-00805f9b34fb` | Commands | write |
| `0000a7a4-0000-1000-8000-00805f9b34fb` | Answers | notify |
| `0000180f-0000-1000-8000-00805f9b34fb` | Battery Service | service |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery Level | read, notify |

### Messages

`55 aa`, command, length, `01`, data, `02`. Answers leave out the `01` and the last `02`.

| Do | Send |
|----|------|
| Auto light on, newer models | `55 aa 15 01 01 01 02` |
| Auto power-on, on | `55 aa 35 01 01 01 02` |
| Ask for auto power-on | `55 aa 35 00 01 02` |
| Left turn light | `55 aa 13 0b 01 00 03 3f 00 c8 01 f0 05 ff 3f 00 02` |
| Right turn light | `55 aa 13 0b 01 01 03 3f 00 c8 01 f0 05 ff 3f 00 02` |

A message with `b0` or `b2` means that the helmet noticed a fall, and `b3` that it was cancelled.

See `device-specs/devices/livall-helmet.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the services by product, the frame and the light and power commands
- **Maybe**: which model takes the long or the short auto light command
- **Maybe**: which models take the short turn light messages that the spec also lists
- **Maybe**: what remote key each number stands for
- **Maybe**: the meaning of several messages that only have a number here
- **Unknown**: The light pattern bytes.
- **Unknown**: The ski helmet's own commands.
- **Not tested**: none of this was run on a device by this project.

## References

- [EVO21 manual](https://cdn.shopify.com/s/files/1/0280/7408/2352/files/EVO21.pdf?v=1735551617)
- [MC1 and MC1 Pro manual](https://cdn.shopify.com/s/files/1/0280/7408/2352/files/MC1_-345-0MC126-A000-230705.pdf?v=1735551937)
