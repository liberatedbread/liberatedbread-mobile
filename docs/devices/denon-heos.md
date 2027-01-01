# Denon and Marantz HEOS players

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Denon / Marantz (Sound United)
> **Manufacturer Status**: Active

## Overview

Speakers, sound bars and amplifiers with HEOS built in. One of them answers for all of them over a text protocol on TCP port 1255. Denon publishes it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | high |

1. Add the player in the HEOS app.
2. Open TCP port 1255 on any one player.
3. Send heos://player/get_players.

Put the player on the network first. Control then needs no account.

## Pairing

Any client on the network can control the players.

## Protocol Summary

Send a line of text that ends with CR LF. The answer is one line of JSON.

| Line | Use |
|---|---|
| `heos://player/get_players` | Players and their `pid` |
| `heos://player/set_play_state?pid=1&state=play` | play, pause or stop |
| `heos://player/set_volume?pid=1&level=20` | 0 to 100 |
| `heos://player/set_mute?pid=1&state=on` | on or off |
| `heos://player/play_next?pid=1` | Next |
| `heos://player/get_now_playing_media?pid=1` | What is playing |
| `heos://group/set_group?pid=1,2` | Group players |
| `heos://system/register_for_change_events?enable=on` | Be told about changes |
| `heos://system/heart_beat` | Keep the link open |

Use one connection for commands and a second for events.

## How sure are we?

- **From the vendor's document:** the whole text protocol.
- **From the app only:** the Bluetooth setup service.
- Streaming services need the owner's HEOS account. Local control does not.

See `device-specs/devices/denon-heos.yaml` for the full spec.
