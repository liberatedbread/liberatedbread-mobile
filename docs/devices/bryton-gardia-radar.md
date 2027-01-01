# Bryton Gardia R300L radar

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Bryton
> **Manufacturer Status**: Active

## Overview

A radar and light for the back of a bike. It sends up to eight vehicles over Bluetooth in its own format, which is not the Garmin one.

!!! warning "Do not rely on this data to stay safe on the road."
    Vehicles can be missed, late or wrong. Keep looking behind you.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Turn the radar on.
2. Connect and subscribe to f3641401-00b0-4240-ba50-05ca45bf8abc.

Nothing to set up.

## Pairing

The sources do not say whether a bond is needed.

## Protocol Summary

One message has two halves of eight bytes, each for four vehicles. The first vehicle is in the
lowest bits.

| Byte | Meaning |
|---|---|
| 0 | `30` |
| 1 | Threat level, 2 bits for each vehicle |
| 2 | Side, 2 bits for each vehicle |
| 3–5 | Distance, 6 bits for each vehicle |
| 6–7 | Speed, 4 bits for each vehicle |
| 8 | `31` |
| 9 | Threat level, vehicles 5 to 8 |
| 10 | Side, vehicles 5 to 8 |
| 11–13 | Distance, vehicles 5 to 8 |
| 14–15 | Speed, vehicles 5 to 8 |
| 16 | Light mode: 0 off, 1 day flash, 2 night flash, 3 group ride, 4 low solid, 5 high solid |
| 17 | Battery hours |
| 18 | Options, not always sent: bit 0 brake light, bit 1 flash for vehicles |

To set the light, write `a0 02`, a number, and two check bytes. The numbers differ from the ones
above: 1 high solid, 2 low solid, 3 group ride, 4 night flash, 5 day flash, 6 off.

## How sure are we?

- **From the app:** the service, where each field sits, and the light commands.
- **Unclear:** whether the radar advertises its own service. The app looks for the standard cycling service and we go by name.
- **Raw on purpose:** distance and speed. Their units are not known.

See `device-specs/devices/bryton-gardia-radar.yaml` for the full spec.
