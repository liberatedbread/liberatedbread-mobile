# SofaBaton X1, X1S and X2 remote hubs

> **Status**: Spec Available (untested)
> **Protocol**: LAN (UDP and TCP)
> **Manufacturer**: SofaBaton
> **Manufacturer Status**: Active

## Overview

Universal remotes with a hub for infrared, Bluetooth and Wi-Fi devices. Once the hub is on the home
network, a client can list its devices and activities and press any key without the cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account`, `none` |
| Confidence | medium (not tried by this project) |

The hub gets its Wi-Fi details from the vendor app over Bluetooth. That part was not read. After that the local connection needs no account.

## Pairing

None on the network. Anyone there can press keys.

## Protocol Summary

Frame: `A5 5A`, data length, operation, data, sum. The sum is the low byte of all bytes before it.

The client is the TCP server. It sends the hub a UDP message with its own address and port, and the hub
connects to it.

| Frame | Use |
|---|---|
| `A5 5A 00 C1 C0` | Search, UDP broadcast to port 8102 |
| `A5 5A 0C C3 …` | Ask the hub to connect |
| `A5 5A 00 0A 09` | List devices |
| `A5 5A 00 3A 39` | List activities |
| `A5 5A 02 3F <id> <key> <sum>` | Press a key |

See `device-specs/devices/sofabaton-x-hub.yaml` for the full spec.

## How sure are we?

The search, the connection and the frames are clear in the vendor's app. Keys 198 and 199 as on and off,
and the positions in an activity, come from an open project that runs on real hubs. Some operation names are guesses, and those that could erase something are
listed only so that nobody sends them by accident.

## References

- [SofaBaton X1S manual](https://www.sofabaton.com/wp-content/uploads/2024/03/X1S-Instruction-manual-2023124.pdf)
- [home-assistant-sofabaton-x1s](https://github.com/m3tac0de/home-assistant-sofabaton-x1s)
- [ha-sofabaton-hub](https://github.com/yomonpet/ha-sofabaton-hub)
