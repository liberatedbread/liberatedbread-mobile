# RaceChrono DIY GPS and CAN Devices

> **Status**: Spec Available (not tested on hardware here)
> **Protocol**: BLE
> **Manufacturer**: Home-built, to RaceChrono's public API
> **Manufacturer Status**: Active

## Overview

These are home-built boxes that send GPS position or a vehicle's CAN messages to a phone.
They follow the Bluetooth API that RaceChrono publishes for its lap-timing app, so any
client can read them. No account or pairing is needed.

A device can offer GPS, CAN, a display feed, or any mix.

Machine-readable spec: `device-specs/devices/racechrono-ble-diy.yaml`.

## Connecting

Scan for the service `1FF8`. The example devices are named `RC DIY #` and part of their
address, but builders can choose any name. Connect and subscribe to what you need.

| Characteristic | What it does |
|---|---|
| `0001` | CAN messages |
| `0002` | Chooses which CAN messages to send |
| `0003` | GPS position, speed and altitude |
| `0004` | GPS date and hour |
| `0005`, `0006` | Values for a device with a display |

## GPS

Numbers are high byte first. The time within the hour is in `0003` and the date and hour
are in `0004`. Use them together only when the top three bits of both match.

Altitude and speed have a normal and a coarser form. When the top bit is set, the low 15
bits are metres plus 500, or tenths of a km/h. `FFFF` means not known.

The position is personal, and the example devices send it to anyone in range. Keep it out
of logs.

## CAN

Each notification is a CAN ID, **low byte first**, then 1 to 16 bytes of data. Write a
filter to `0002` first:

| Filter | Write |
|---|---|
| Nothing | `00` |
| Everything | `01`, then the interval in ms (2 bytes) |
| One more ID | `02`, the interval in ms (2 bytes), the CAN ID (4 bytes) |

In the filter the ID is **high byte first**. The filter only affects the Bluetooth side
and sends nothing to the vehicle.

What the messages mean depends on the vehicle, and is not part of this spec.

## Setup, pairing and reset

There is nothing to set up, pair or reset. The API stores nothing on the device.

## References

- [RaceChrono DIY Bluetooth API](https://github.com/aollin/racechrono-ble-diy-device)
- [RaceChrono DIY tutorial](https://racechrono.com/article/2572)
