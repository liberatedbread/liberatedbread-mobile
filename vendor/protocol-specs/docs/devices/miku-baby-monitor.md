# Miku Pro Baby Monitor

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Miku
> **Manufacturer Status**: Active

## Overview

A baby monitor that is set up over Bluetooth and then works through the maker's cloud. The setup characteristics are known.

!!! warning "Safety"
    This is not a medical or safety monitor. Do not rely on its breathing display to notice that a baby is in trouble.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (not tried by this project) |

The app reads the network list, then writes JSON texts with the network, the WPA key and its certificate. The last steps use the maker's cloud.

1. Connect and read the network list.
2. Write the network message, then read the state once a second.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

| Service | Characteristic | Use |
|---|---|---|
| `3eea822f-5408-4869-9512-9cf79a6e51ed` | `56cac538-78c1-4016-8479-bb2f29df2bc8` | State |
| `3eea822f-5408-4869-9512-9cf79a6e51ed` | `56cac538-78c1-4016-8479-bb2f29df2bc9` | Error |
| `3eea822f-5408-4869-9512-9cf79a6e51ed` | `ef38a441-9f88-42d0-86ba-994335c13fd0` | Setup text |
| `3eea822f-5408-4869-9512-9cf79a6e51ed` | `ef38a441-9f88-42d0-86ba-994335c13fd1` | IP address |
| `3eea822f-5408-4869-9512-9cf79a6e51ed` | `ef38a441-9f88-42d0-86ba-994335c13fd2` | Fingerprint |
| `379ea4d9-70dc-46d4-a5f7-528bc1584eb6` | `969bf6af-2dcb-4265-a964-2a1268da8b60` | Count |
| `379ea4d9-70dc-46d4-a5f7-528bc1584eb6` | `969bf6af-2dcb-4265-a964-2a1268da8b61` | List part 1 |
| `379ea4d9-70dc-46d4-a5f7-528bc1584eb6` | `969bf6af-2dcb-4265-a964-2a1268da8b62` | List part 2 |
| `379ea4d9-70dc-46d4-a5f7-528bc1584eb6` | `969bf6af-2dcb-4265-a964-2a1268da8b63` | List part 3 |
| `379ea4d9-70dc-46d4-a5f7-528bc1584eb6` | `969bf6af-2dcb-4265-a964-2a1268da8b64` | List part 4 |
| `379ea4d9-70dc-46d4-a5f7-528bc1584eb6` | `969bf6af-2dcb-4265-a964-2a1268da8b65` | List part 5 |
| `329ea4d9-70dc-46d4-a5f7-528bc1584eb6` | | Certificates |

The network message is JSON with `msg_id`, `ssid`, `password`, `paircode` and `datetime`. The `password` is
the WPA key in hex, not the password itself. The spec has every message.

## How sure are we?

The UUIDs, the services and the messages are clear in the app. Nothing was sent to a monitor.

Not known yet:

- Whether any local video exists.

See `device-specs/devices/miku-baby-monitor.yaml` for the full spec.
