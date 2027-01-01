# Hollyland Mars and Pyro Wireless Video

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi, UDP and RTSP
> **Manufacturer**: Hollyland

## Overview

Wireless video links for cameras. A phone or computer can join the unit's Wi-Fi
and watch the picture.

## Initial Setup

Turn on Wi-Fi in the unit's menu and join it. The name starts `HLD_` and is on its
screen. The factory password is `12345678`.

**Factory reset**: not known. The two manuals we read do not say.

## Protocol Summary

A 19-byte message to UDP port 60006 finds the unit. The picture is RTSP on port
60004, for example `rtsp://192.168.218.10:60004/sub1`. Control messages use the
same frame with other command numbers, on TCP port 60007 after a login message.

Units whose network name starts `HLD_13` use the address `192.168.218.15`, search
port 7001 and control port 60003.

## How sure are we?

- **Read in the app's code**: the frame, the search, the login, the ports, the
  video address and the command numbers.
- **Unknown**: if the picture needs the login.

## References

- [Hollyland Mars 4K downloads](https://www.hollyland.com/download/mars-4k)

See `device-specs/devices/hollyland-wireless-video.yaml` for the full spec.
