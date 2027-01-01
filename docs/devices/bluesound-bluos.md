# Bluesound and BluOS players

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi / Ethernet, HTTP
> **Manufacturer**: Bluesound (Lenbrook)
> **Manufacturer Status**: Active

## Overview

Streaming players, amplifiers and speakers that run BluOS. They take plain HTTP requests on the
home network, with no password and no account. The maker publishes the interface.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Local port | 11000, or what mDNS says |
| Account | Not needed for control |
| Confidence | medium (not tried by this project) |

Put the player on the network with a cable or the BluOS app. Then look for `_musc._tcp` with mDNS.

**Factory reset**: Unplug the player for 30 seconds and plug it in. When the light turns red, hold
Play/Pause for about 30 seconds until it blinks red, then let go. This erases the Wi-Fi details,
music shares and playlists.

## Pairing

None. Anyone on the network can control the player.

## Protocol Summary

Send HTTP GET requests and read XML.

| Task | Request |
|---|---|
| What is playing | `/Status` |
| Name, model, group | `/SyncStatus` |
| Play, pause, stop | `/Play`, `/Pause`, `/Stop` |
| Next, previous | `/Skip`, `/Back` |
| Volume | `/Volume?level=30` |
| Mute | `/Volume?mute=1` |
| Preset | `/Preset?id=1` |
| Group | `/AddSlave?slave=192.168.1.51&port=11000` |

Do not poll fast. Add `timeout=100` and the last `etag` to `/Status`, and the player answers when
something changes.

The spec also describes LSDP, a UDP search on port 11430 for networks that block mDNS.

See `device-specs/devices/bluesound-bluos.yaml` for the full spec.

## How sure are we?

Fairly sure. The maker documents all of it and several open clients use it. This project has not
tried it on a player.

## References

- [BluOS Custom Integration API 1.7](https://bluos.io/wp-content/uploads/2025/06/BluOS-Custom-Integration-API_v1.7.pdf)
- [Home Assistant Bluesound integration](https://www.home-assistant.io/integrations/bluesound/)
- [pyblu](https://github.com/LouisChrist/pyblu)
- [blucli](https://github.com/steipete/blucli)
