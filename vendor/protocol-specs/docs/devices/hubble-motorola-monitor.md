# Motorola and Hubble Baby Monitors

> **Status**: Spec Available (untested)
> **Protocol**: LAN HTTP, RTSP
> **Manufacturer**: Binatone (Motorola, Hubble)

## Overview

Wi-Fi baby cameras of the Hubble Connected family. They answer plain web requests
on the local network.

## Initial Setup

The camera opens its own Wi-Fi, `CameraHD-` and a number, for setup. Later,
find its address in the router.

**Factory reset** (not tried here): hold the PAIR button for about 20 seconds and let go when the
camera says that it resets. Then add it again. From the manuals of the VM85 Connect and PIP1610 HD.

## Protocol Summary

Requests look like `http://<camera>/?action=command&command=get_version`. The
reply is text: the command name, a colon and the value. Live video is RTSP at `rtsp://<camera>:6667/blinkhd`, with a user
and password that the camera gives.

## How sure are we?

- **Read in the app's code**: the request form, the command names, the setup
  address and the video port.
- **Maybe**: that a given model still answers on port 80, and the mDNS name.
- **Unknown**: the value ranges.

## References

- [ctxis/stun-remote-control](https://github.com/ctxis/stun-remote-control)
- [hubble-connected-home-assistant](https://github.com/jingle-jew/hubble-connected-home-assistant)
- [homebridge-hubble-temp](https://github.com/onderweg/homebridge-hubble-temp)

See `device-specs/devices/hubble-motorola-monitor.yaml` for the full spec.
