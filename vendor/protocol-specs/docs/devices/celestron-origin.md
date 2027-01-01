# Celestron Origin observatory

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Celestron
> **Manufacturer Status**: Active

## Overview

A telescope with a built-in camera and computer. It makes its own Wi-Fi network or joins yours, and is controlled with JSON messages over a WebSocket.

!!! warning "The telescope moves by itself."
    Keep hands and cables clear. Never let it point near the Sun without a solar filter.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `none` |
| Confidence | medium |

1. Turn the telescope on and join its Wi-Fi network.
2. Open ws://<device>/SmartScope-1.0/mountControlEndpoint.
3. Send GetStatus.

Join the telescope's own network, or the one it has joined.

## Pairing

The simulator asks for no sign-in. Anyone on the network can probably control the telescope.

## Protocol Summary

`<device>` is the fixed address listed in the spec under `fixed_addresses`.

| Part | Value |
|---|---|
| WebSocket | `ws://<address>/SmartScope-1.0/mountControlEndpoint` |
| Pictures | `http://<address>/SmartScope-1.0/dev2/Images/Temp/` |
| Announcement | UDP 55555 |

Each message is JSON with `Command`, `Destination`, `Source`, `SequenceID` and `Type`.
Replies add `ErrorCode` and `ErrorMessage`.

`Destination` is a part such as `Mount`, `TaskController`, `Camera` or `System`. Coordinates are in radians, J2000.

Useful commands: `GetStatus`, `GetVersion`, `GetModel`, `GetBrightnessLevel`, `GotoRaDec`,
`RunImaging`, `CancelImaging`. The spec lists which `Destination` each command needs. For
example, `GotoRaDec` goes to `Mount` with `Ra` and `Dec`, and `GetVersion` goes to `System`.

## How sure are we?

- **From the app:** most command names, the JSON keys, and the address <device>.
- **From the simulator:** the path, the port and the announcement. Its author works with a real telescope.
- **Two sources disagree:** the wording of the announcement differs between the simulator's code and its notes. The app looks for the word Origin and reads the address after the last space.

See `device-specs/devices/celestron-origin.yaml` for the full spec.
