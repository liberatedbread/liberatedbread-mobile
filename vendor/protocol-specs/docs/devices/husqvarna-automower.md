# Husqvarna Automower (Bluetooth)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Husqvarna

## Overview

Robot mowers that a client can read and control over Bluetooth. It can read
state, battery and next start, and it can pause, park and start the mower. The
owner PIN is needed. Water valves of the same family are on the
[gardena-bluetooth](gardena-bluetooth.md) page.

## Initial Setup

Put the mower in pairing mode as the manual says. Bond with it, open a link and
enter the PIN. Do not guess PINs. Wrong ones block the login.

**Factory reset**: not recorded. A command resets the user settings.

## Protocol Summary

| UUID | Role |
|------|------|
| `98bd0001-0b0e-421a-84e5-ddbf75dc6de4` | Service |
| `98bd0002-0b0e-421a-84e5-ddbf75dc6de4` | Send |
| `98bd0003-0b0e-421a-84e5-ddbf75dc6de4` | Receive |

A frame is `02 fd`, length, link number, type, check, payload, check, `03`. Both
checks are CRC-8. A command is a family number, a command number and data.

| Command | Family, number |
|---------|----------------|
| Enter PIN | 4664, 4 |
| State | 4586, 2 |
| Activity | 4586, 3 |
| Battery level | 4106, 20 |
| Name | 4698, 3 |
| Pause | 4586, 5 |
| Park until next start | 4658, 5 |
| Mow now for some seconds | 4658, 3 |

The mower can also send events on its own. The spec lists them, with the common
error codes.

The advertisement also tells state and activity without a connection.

## How sure are we?

- **Read in the app's code**: the frame, the checks and the command table.
- **Backed up**: an open library uses the same link.
- **Worked out, not captured**: the example frames in the spec.
- **Unknown**: how to write the schedule safely.

## References

- [alistair23/AutoMower-BLE](https://github.com/alistair23/AutoMower-BLE)
- [Home Assistant: Husqvarna Automower BLE](https://www.home-assistant.io/integrations/husqvarna_automower_ble/)
- [Husqvarna developer portal](https://developer.husqvarnagroup.cloud/)

See `device-specs/devices/husqvarna-automower.yaml` for the full spec.
