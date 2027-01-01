# Libratone Zipp and Zipp Mini

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi (UDP)
> **Manufacturer**: Libratone
> **Manufacturer Status**: Active

## Overview

Battery speakers with Wi-Fi and Bluetooth. On the network they take small UDP messages with no
login, so anyone on the network can control them.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: join Wi-Fi |
| Method | `softap_http` |
| Confidence | medium (not tried here) |

1. Zipp: hold PlayDirect to start setup, join the open `Libratone` network and use the setup page.
2. Zipp Mini: hold the nightingale button for 2 seconds, then use the app or an iPhone's Wi-Fi settings.

## Pairing

None. There is no login.

## Protocol Summary

Send to UDP 7777. Answers always go to port 7778 on the client, and changes to port 3333.

`aa aa`, `01` read or `02` set, command (2 bytes), `00`, two bytes that are not zero, length
(2 bytes), text. Numbers have the high byte first.

| Command | Text |
|---|---|
| 40 | `PLAY` `PAUSE` `STOP` `NEXT` `PREV` `TOGGL` `MUTE` `UNMUTE` |
| 64 | Volume, `0` to `100` |
| 51 | What it is doing |
| 256 | Battery, answered as 257 |
| 3 | `<client address>,3333` to hear about changes |

To find speakers, send `M-SEARCH * HTTP/1.1` to 239.255.255.250 port 1800.

## How sure are we?

- **Good:** the message format, playback and volume. Two open-source clients agree.
- **Disputed:** how to put it to sleep (`02` or `20`), and which command acknowledges a change.
- **Maybe:** ten command numbers known only as names. The spec lists them and says not to set them.
- **Not known:** whether the Zipp 2 and Zipp Mini 2 work this way.

See `device-specs/devices/libratone-zipp.yaml` for the full spec.
