# TiVo Network Remote (DVRs and Minis)

> **Status**: Spec Available (unverified)
> **Protocol**: LAN (TCP 31339, ASCII lines)
> **Manufacturer**: TiVo (Xperi)
> **Manufacturer Status**: Unsupported — hardware sales ended 1 October 2025

## Overview

TiVo stopped selling DVRs on 1 October 2025, leaving a large fleet of Series 3,
Premiere, Roamio, Bolt and Edge boxes and Minis. Each one has a local remote
socket that needs no account: with **Network Remote Control** enabled it takes
plain-text commands on TCP 31339 that press remote buttons, jump to screens and
tune channels, and it reports the channel back as text.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes — enable Network Remote Control (off by default from software 9.4) |
| Method | `device_ui` |
| Discovery | mDNS `_tivo-remote._tcp` (only while enabled); legacy TiVoConnect beacon on UDP/TCP 2190 |
| Passphrase protection | not_applicable — the socket has no authentication |
| Confidence | medium |

**Enabling**: TiVo Central, Messages & Settings, Settings, then Remote, CableCARD
& Devices, then Network Remote
Control, Enabled. On Virgin Media boxes: Help & Settings, Settings, Devices.

**Factory reset**: Help, then Restart or Reset — never needed for this protocol,
and it turns the setting back off.

## Protocol Summary

One uppercase command per line, single spaces between parameters,
CR-terminated. Plan for one client at a time (connect, act, disconnect):
openHAB reports that an open connection locks others out, although TiVo's
document speaks of "all open clients". Clients pause 100–200 ms between
commands; TiVo says the box queues key presses and handles them in order.

| Command | Meaning |
|---------|---------|
| `IRCODE <key>` | Press a remote button (`UP`, `SELECT`, `TIVO`, `PLAY`, `NUM0`…) |
| `KEYBOARD <key>` | Type a key (Premiere and later; TiVo publishes no minimum software) |
| `TELEPORT TIVO\|LIVETV\|GUIDE\|NOWPLAYING` | Jump to a screen |
| `SETCH <n>` / `SETCH <major> <minor>` | Tune (must be on Live TV) |
| `FORCECH <n>` | Tune, cancelling a recording if needed |

| Reply | Meaning |
|-------|---------|
| `CH_STATUS 0702 LOCAL` | Current channel; sent on connect (seen by clients) and to every open client after a channel change. `LOCAL` = the remote control, `REMOTE` = a network client, `RECORDING` = the box itself |
| `CH_FAILED NO_LIVE` | Not on Live TV; also `RECORDING` (`SETCH` only), `MISSING_CHANNEL` (no channel given), `MALFORMED_CHANNEL` (not an integer), `INVALID_CHANNEL` (not in the lineup). Sent only to the client that asked |
| `LIVETV_READY` | Live TV is up after `TELEPORT LIVETV`; the other screens send no success reply |
| `MISSING_TELEPORT_NAME` | `TELEPORT` sent without a screen name |
| `INVALID_COMMAND`, `COMMAND_TIMEOUT` | Informational, reported by clients only; `COMMAND_TIMEOUT` is harmless |

TiVo's own protocol PDF is gone from tivo.com, but version 1.1 (2011) and the
earlier Draft 3 (2008) survive and are the source for the commands and replies.
Later additions and observed behaviour come from the openHAB binding and
McBrine's Network Remote. Whether a Mini accepts
`SETCH` is unknown.

See `device-specs/devices/tivo-network-remote.yaml` for the full spec.

## References

- [openHAB TiVo binding](https://www.openhab.org/addons/bindings/tivo/)
- [wmcbrine/tivoremote](https://github.com/wmcbrine/tivoremote)
- [TiVoConnect discovery specification (2003)](https://tivopod.sourceforge.net/tivoconnect.pdf)
- [TiVo Roamio Viewer's Manual](https://www.manualslib.com/manual/1305417/Tivo-Roamio.html)
