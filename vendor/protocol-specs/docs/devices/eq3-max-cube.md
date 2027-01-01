# eQ-3 MAX! Cube LAN Gateway

> **Status**: Spec Available (untested)
> **Protocol**: TCP 62910 (text lines with base64) and UDP 23272 on the home network
> **Manufacturer**: eQ-3
> **Manufacturer Status**: Cloud closed 1 July 2023

## Overview

A wired gateway for MAX! radiator thermostats, wall thermostats, window
contacts and eco switches on 868.3 MHz. Local control needs no account, no
password and no internet. The vendor's phone app was cloud only and no longer
works.

Anyone on the network can control the Cube. Keep it off guest networks.

## Initial Setup

Connect the Cube to the router. It uses DHCP, or `192.168.0.222` if that
fails. Send `eQ3Max*`, a zero byte, ten `*` and `I` to UDP port 23272. The
answer holds the serial number, radio address and firmware.

## Session

1. Connect to TCP 62910. The Cube speaks first: `H:`, `M:`, `C:` lines, then `L:`.
2. Wait for `L:`. Then send one command at a time. Lines end with CR LF.

| Line | Use |
|------|-----|
| `l:` | State of every device |
| `c:<address>` | Settings of one device |
| `s:<base64>` | Send a radio frame, such as a new temperature |
| `z:<minutes>,G,<room>` | Keep a room awake |
| `n:003c` / `x:` | Start and stop pairing |
| `q:` | Close |

To set 19 °C, manual, for a made-up device `0A0B0C` in room 1, send
`s:AARAAAAACgsMAWY=`. The last byte is the temperature times 2, with the mode in
the top two bits.

The radio may send for only 1 % of each hour. Every `S:` answer gives the
share used and says whether the frame was thrown away.

## How sure are we?

**Well supported.** Discovery, the greeting, `l:`, `n:`, `x:`, `v:` and `q:`
appear in public captures. Community notes, a Python client and the vendor's
PC software agree on the temperature frame.

**Maybe.**

- Radiator thermostats report the real temperature only at times.
- One source says the UDP `N` answer is 4 bytes, another says 20.
- The year in vacation mode is 6 bits in the notes and 4 in one vendor version.
- One client at a time is probable, not tested.

The firmware and network-change messages are described, but the spec has no
commands for them.

Nobody on this project has run this against a Cube.

## References

- [Bouni/max-cube-protocol](https://github.com/Bouni/max-cube-protocol)
- [hackercowboy/python-maxcube-api](https://github.com/hackercowboy/python-maxcube-api)
- [MAX! Cube manual](https://www.eq-3.de/downloads/download/max/bda_portal/BC-LGW-O-TW_UM_EN.pdf)

See `device-specs/devices/eq3-max-cube.yaml` for the full spec.
