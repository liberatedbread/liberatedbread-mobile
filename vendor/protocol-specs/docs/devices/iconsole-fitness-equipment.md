# iConsole+ Fitness Machines

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Changyow (sold under many brands)

## Overview

Bikes, rowers, treadmills and cross trainers with an iConsole+ console. A client
can read time, distance, heart rate and power, and set the resistance.

## Initial Setup

Look for a name that starts with `iConsole+`. Subscribe to the reply
characteristic, then send the opening messages in order.

**Factory reset**: not recorded.

## Protocol Summary

| UUID | Role |
|------|------|
| `49535343-fe7d-4ae5-8fa9-9fafd205e455` | Service, shared by many products |
| `49535343-8841-43f4-a8d4-ecbe34729bb3` | Commands |
| `49535343-1e4d-4bd9-ba61-23c647249616` | Replies |

A frame is `f0`, action, client, machine type, data, sum. Data bytes have 1
added. Two-byte values are hundreds and ones, not high and low bytes.

| Sent | Meaning |
|------|---------|
| `f0 a0 01 00 91` | Hello. The reply `b7` gives the machine type |
| `f0 a5 01 e7 02 7f` | Start |
| `f0 a2 01 e7 7a` | Read status |

Each kind of machine has its own status layout. All are in the spec.

## How sure are we?

- **Seen in a published capture**: the frame, the opening and the rower values.
- **From the app only**: the bike and treadmill layouts, and the level command.
- **Maybe**: the names of the two stroke values, and how the machine type byte is
  sent.
- We have not tried a machine.

## References

- [qdomyos-zwift iConsole+ rower capture, issue 2901](https://github.com/cagnulein/qdomyos-zwift/issues/2901)
- [qdomyos-zwift issue 2442](https://github.com/cagnulein/qdomyos-zwift/issues/2442)
- [qdomyos-zwift iConsole bike](https://github.com/cagnulein/qdomyos-zwift/tree/afd4f90db35ed7ee29c76a6c19b84de4cf558922/src/devices/iconsolebike)
- [iConsole+ app manual](https://cdn.insportline.eu/file/iConsole___EN.pdf)

See `device-specs/devices/iconsole-fitness-equipment.yaml` for the full spec.
