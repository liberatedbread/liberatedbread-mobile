# Audio Pro multiroom speakers

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi, HTTP
> **Manufacturer**: Audio Pro
> **Manufacturer Status**: Active

## Overview

The first Audio Pro Wi-Fi speakers: Addon C3, C5 and C10, Link 1 and Drumfire. They have a
LinkPlay module and take plain HTTP requests with no password.

Newer LinkPlay products are in [WiiM and LinkPlay streamers](wiim-linkplay.md).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Account | Not needed |
| Start setup | Press Wi-Fi Connect on the back |
| Confidence | medium (not tried by this project) |

Press Wi-Fi Connect, join the network of the speaker and send the home network. The name and
password are written as hex digits.

## Pairing

None. Anyone on the network can use the speaker.

## Protocol Summary

Send `GET /httpapi.asp?command=` and a command.

| Task | Command |
|---|---|
| Name and firmware | `getStatusEx` |
| Play state | `getPlayerStatus` |
| Pause, play | `setPlayerCmd:pause`, `setPlayerCmd:resume` |
| Volume | `setPlayerCmd:vol:30` |
| Preset | `MCUKeyShortClick:1` |
| Input | `setPlayerCmd:switchmode:line-in` |
| Group | `multiroom:getSlaveList` |

See `device-specs/devices/audio-pro-linkplay.yaml` for the full spec.

## How sure are we?

The commands are widely used on LinkPlay modules and most are in the maker's app too. We did not
check each one on these models. The Bluetooth setup is for later modules and is a guess here.

## References

- [Arylic HTTP API](https://developer.arylic.com/httpapi/)
- [python-linkplay](https://github.com/Velleman/python-linkplay)
- [LinkPlayApi](https://github.com/AndersFluur/LinkPlayApi)
- [audioPro](https://github.com/PEKKA1117/audioPro)
