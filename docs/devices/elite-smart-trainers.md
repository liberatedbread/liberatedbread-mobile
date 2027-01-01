# Elite smart trainers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Elite
> **Manufacturer Status**: Active

## Overview

Elite trainers follow the standard Bluetooth fitness services. They also have an Elite service that sets a power, a level or a slope.

!!! warning "The brake changes while you ride"
    A high power or slope can stop the pedals at once. Start low.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE; some models also Wi-Fi |
| Bluetooth name | `DIRETO X…`, `SUITO…`, `TUO…`, `JUSTO…`, `AVANTI…`, `RIVO…`, `ZUMO…`, `NERO…`, `FUORIPISTA…` |
| Advertised service | `347b0001-7635-408b-8918-8ff3949ce592` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

No account or login was seen on the Bluetooth side.

1. Close the vendor app on every phone nearby.
2. Scan for the device and connect.
3. Turn on notifications.
4. Write a low level to the brake characteristic.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

No pairing step was seen in the code we read. It may still happen on a real device.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0010-7635-408b-8918-8ff3949ce592` | write | Brake |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0011-7635-408b-8918-8ff3949ce592` | notify | Out of range |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0012-7635-408b-8918-8ff3949ce592` | write | Memory request |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0013-7635-408b-8918-8ff3949ce592` | read | Memory data |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0014-7635-408b-8918-8ff3949ce592` | notify | Memory result |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0015-7635-408b-8918-8ff3949ce592` | notify | Pedalling analysis |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0018-7635-408b-8918-8ff3949ce592` | write | Rider and bike weight |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0019-7635-408b-8918-8ff3949ce592` | read | Abilities |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b001a-7635-408b-8918-8ff3949ce592` | write, notify | Other devices |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0050-7635-408b-8918-8ff3949ce592` | notify | Wi-Fi status |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0051-7635-408b-8918-8ff3949ce592` | indicate | Wi-Fi scan result |
| Elite trainer control `347b0001-7635-408b-8918-8ff3949ce592` | `347b0052-7635-408b-8918-8ff3949ce592` | write | Wi-Fi commands |
| Cycling Power `00001818-0000-1000-8000-00805f9b34fb` | `00002a63-0000-1000-8000-00805f9b34fb` | notify | Power measurement |
| Cycling Power `00001818-0000-1000-8000-00805f9b34fb` | `00002a66-0000-1000-8000-00805f9b34fb` | write, indicate | Power control point |
| Speed and cadence `00001816-0000-1000-8000-00805f9b34fb` | `00002a5b-0000-1000-8000-00805f9b34fb` | notify | Speed and cadence measurement |
| Fitness Machine `00001826-0000-1000-8000-00805f9b34fb` | `00002ad2-0000-1000-8000-00805f9b34fb` | notify | Indoor bike data |
| Fitness Machine `00001826-0000-1000-8000-00805f9b34fb` | `00002ad9-0000-1000-8000-00805f9b34fb` | write, indicate | Control point |
| Fitness Machine `00001826-0000-1000-8000-00805f9b34fb` | `00002ada-0000-1000-8000-00805f9b34fb` | notify | Machine status |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `set_power` | `00 {watts}` | Hold a target power. | reported, advanced |
| `set_level` | `01 {level}` | Set a fixed resistance level. | reported, advanced |
| `set_slope` | `02 {slope} 50 33 7f 64` | Simulate a slope. | reported, advanced |
| `set_weight` | `{rider} {bike}` | Send the rider and bike weight in kg. | reported |

See `device-specs/devices/elite-smart-trainers.yaml` for every field.

## How sure are we?

Well supported:

- The three brake commands. They are plain in the app.
- The standard services.

Maybes:

- The fixed four bytes at the end of the slope command.
- Which models have the Elite service.

Still unknown:

- The unit of the pedalling values.
- The values of the Wi-Fi states.
- How to calibrate or reset a trainer. Use the vendor app.

## References

No public page about this protocol was found in the research.
