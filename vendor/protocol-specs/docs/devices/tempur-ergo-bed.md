# TEMPUR-Ergo Wi-Fi bed base

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN (UDP)
> **Manufacturer**: Tempur-Pedic
> **Manufacturer Status**: Active

## Overview

This bed base listens on the home network. A few bytes over UDP move the head or legs,
go to a stored position, or start the massage. There is no account and no password.

The app and an open client that runs on a real bed use exactly the same bytes.

Machine-readable spec: `device-specs/devices/tempur-ergo-bed.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Passphrase protection | plaintext |
| Confidence | medium |

!!! warning
    These commands move a bed. Make sure that nobody, and no pet, is under or
    between its parts.

1. Read the network name on the label of the Wi-Fi module.
2. Join that network with the phone.
3. Enter the home network in the app.
4. Listen on UDP 55555.

## Commands

Send to UDP port 50007. The last byte is the XOR of the four before it.

| Bytes | Does |
|-------|------|
| `fe` and `LOGICDATAOPEN` | Wakes the controller |
| `33 05 32 0a 94 5c 04 00 cc` | Flat |
| `33 05 32 18 94 53 00 05 c2` | Head up a little |
| `33 05 32 18 94 54 00 05 c5` | Head down a little |
| `33 05 32 18 94 51 01 00 c4` | Legs up a little |
| `33 05 32 18 94 52 01 00 c7` | Legs down a little |
| `33 05 32 03 94 5c 00 00 c8` | Stored position 1 |
| `33 05 32 0a 94 86 00 00 12` | Massage off |

## How sure are we?

- **Well supported:** all movement and massage commands, the checksum, the beacon and the wake-up. The app and a working client agree.
- **From the app only:** storing a position, reading the MAC address, the LED command and the module's HTTP pages.
- **Less sure:** which bed models have this module. Look for the label with a WM network name.
- **Not possible:** reading the position. The bed never reports it.

## References

- [ha-tempurpedic](https://github.com/ben-j-h/ha-tempurpedic): Home Assistant
  integration that runs on a TEMPUR-Ergo base.
- [Owner's
  manuals](https://help.tempurpedic.com/hc/en-us/sections/27054869441687-Owner-s-Manual):
  The maker's list of manuals.
