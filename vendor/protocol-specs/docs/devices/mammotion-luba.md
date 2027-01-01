# Mammotion Luba and Yuka Robot Mowers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Mammotion
> **Manufacturer Status**: Active

## Overview

Robot lawn mowers. Over Bluetooth they take the Espressif setup frames carrying JSON or protobuf messages, and an open client controls them that way.

!!! danger "Safety"
    These machines drive by themselves with spinning blades. Never send a movement or blade command unless you can see the mower and nobody, no child and no animal is on the grass. Use the red stop button before touching it. Movement and blade commands are documented as advanced and are not bound to an entity.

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

Write to `ff01`, listen on `ff02`. Application data goes in frames starting `4d`. Status and control are protobuf messages defined in PyMammotion.

The mower's Wi-Fi network can be set with the standard Espressif messages. The password goes as plain text.

| Service | Characteristic | Use |
|---|---|---|
| `ffff` | `ff01` | To the mower |
| `ffff` | `ff02` | From the mower |

## How sure are we?

Fairly sure of the frame, which an open client uses on real mowers. Movement and blade control are protobuf messages under the driving subject (12) and the navigation subject (11); they are marked advanced and not bound to an entity, and the exact protobuf field layout lives in the cited open client rather than in this spec.

Not known yet:

- Which functions work without the maker's account.
- Message differences between models.

See `device-specs/devices/mammotion-luba.yaml` for the full spec.
