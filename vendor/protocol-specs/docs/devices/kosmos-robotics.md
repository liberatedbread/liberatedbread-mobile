# Thames & Kosmos Robotics: Smart Machines

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Thames & Kosmos / KOSMOS
> **Manufacturer Status**: Active

## Overview

Building kits with a Bluetooth battery box, two motors and a distance sensor. There are two boxes
with different messages. The name and the service tell which one you have.

Box A wants a check byte at the end: the sum of all bytes before it, low byte only. For example
`55 03 E0 00 01` gives `39`.

Lift the model before you connect or send a motor command.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. No pairing step was found in the app.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000f680-0000-1000-8000-00805f9b34fb` | Box A | service |
| `0000f681-0000-1000-8000-00805f9b34fb` | To box A | write without response |
| `0000f684-0000-1000-8000-00805f9b34fb` | From box A | notify |
| `00001a20-0000-1000-8000-00805f9b34fb` | Box B | service |
| `00002a91-0000-1000-8000-00805f9b34fb` | Messages of box B | write, notify |

See `device-specs/devices/kosmos-robotics.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: both sets of services
- **Well supported**: the motor and sensor messages
- **Maybe**: the unit of the distance, which is probably centimetres
- **Maybe**: which kit has which box
- **Unknown**: The size of a motor step in box B.
- **Unknown**: Battery level.
- **Not tested**: none of this was run on a device by this project.

## References

- [App troubleshooting](https://thamesandkosmos.zendesk.com/hc/en-us/articles/360047509453-Robotics-Smart-Machines-and-Robotics-Smart-Machines-Tracks-Treads-App-Troubleshooting)
