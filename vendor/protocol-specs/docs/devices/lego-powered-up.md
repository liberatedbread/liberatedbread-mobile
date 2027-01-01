# LEGO Powered Up, BOOST and Technic hubs

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: LEGO
> **Manufacturer Status**: Active

## Overview

Battery hubs for LEGO models. LEGO publishes the protocol, so this page is short and covers the basics.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: No. Security mode: `unknown`. The protocol works without pairing. The button only wakes the hub.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `00001623-1212-efde-1623-785feabcd123` | LEGO hub | service |
| `00001624-1212-efde-1623-785feabcd123` | Messages | write, write without response, notify |

### Running a motor

`08 00 81 00 11 51 00 32` runs the motor on port A at 50 percent. The same message with `00` at the end
stops it. The last byte is signed: `ce` is minus 50 percent.

Connect, turn on notifications, and wait. The hub reports what is plugged into each port.

See `device-specs/devices/lego-powered-up.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service and the message layout
- **Well supported**: the property and action numbers
- **Well supported**: the motor power range
- **Maybe**: the numbers of newer hubs, which are not in the document
- **Maybe**: which port has which letter on your hub
- **Unknown**: SPIKE and MINDSTORMS Robot Inventor hubs use other messages with their normal firmware.
- **Not tested**: none of this was run on a device by this project.

## References

- [LEGO Wireless Protocol 3.0](https://lego.github.io/lego-ble-wireless-protocol-docs/)
- [node-poweredup](https://github.com/nathankellenicki/node-poweredup)
- [pybricks-micropython](https://github.com/pybricks/pybricks-micropython)
