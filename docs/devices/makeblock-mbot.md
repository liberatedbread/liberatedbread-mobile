# Makeblock mBot and Bluetooth Module

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Makeblock
> **Manufacturer Status**: Active

## Overview

Learning robots with a Makeblock Bluetooth module. The module passes bytes straight to the robot's program, so what works depends on that program.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (not tried by this project) |

Connect and turn on notifications.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `ffe1` | `ffe3` | To the robot |
| `ffe1` | `ffe2` | From the robot |

## How sure are we?

The name and UUIDs are clear in the app. The content is a guess.

Not known yet:

- The frames used by each robot's stock program.

See `device-specs/devices/makeblock-mbot.yaml` for the full spec.
