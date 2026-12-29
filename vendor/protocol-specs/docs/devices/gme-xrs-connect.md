# GME XRS Connect UHF CB Radios

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic
> **Manufacturer**: GME
> **Manufacturer Status**: Active

## Overview

Vehicle CB radios (XRS-330C, 370C, 390C, 335C, 375C and 660) that a phone can control. GME
publishes the commands: plain text lines starting with `AT`. The manual does not say which
Bluetooth service carries them.

The spec leaves out the commands that transmit or change what is transmitted.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Confidence | medium (from the maker's manuals, not tried) |

Pair the phone with the `XRS-` entry, open the serial link and send `AT+GMI`. The radio
answers `GME`.

**Factory reset:** Reset Settings in the radio's menu. Factory Reset erases your channels
and contacts; Reset Radio keeps them.

## Pairing

Confirm the same number on the phone and the radio. On an XRS-330C, 370C or 390C with Secure
Pairing on, choose Pair in the Bluetooth menu first.

## Protocol Summary

End each command with a carriage return. The reply is text, then `OK` or `ERROR`.

| Command | Does |
|---|---|
| `AT+WGCHU`, `AT+WGCHD` | Channel up, down |
| `AT+WGCHS=0,40` | Go to channel 40 |
| `AT+WGAV=10` | Volume, 1-31 |
| `AT+WGSCAN=1` | Start scanning; 0 stops |
| `AT+WGCHR=1,40` | Read a channel |

The radio also sends lines such as `+WGCHS: 1,40` when something changes on its own controls.

See `device-specs/devices/gme-xrs-connect.yaml` for the full spec.
