# Thingino cameras

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Thingino project
> **Manufacturer Status**: Active

## Overview

Thingino turns cloud cameras into local ones. This page shows how to find such a camera,
get pictures and streams from it, and switch between day and night.

Machine-readable spec: `device-specs/devices/thingino-cameras.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Passphrase protection | plaintext |
| Confidence | medium |

1. Join the Wi-Fi that starts with THINGINO-.
2. Open the setup page of the camera and enter the home network and a password for the
   camera.
3. Search for _thingino._tcp on the home network.

## Pictures

Add `?token=` and the API key, or send it as `X-API-Key`.

| Address | Gives |
|---------|-------|
| `/x/ch0.jpg` | One picture |
| `/x/ch0.mjpg` | Moving pictures |

`ch1` is the smaller stream.

## Day and night

`POST /x/json-imp.cgi` with `{"cmd":"daynight","val":"night"}`. Use
`{"cmd":"auto","val":"1"}` to go back to automatic.

## How sure are we?

- **Well supported:** everything here comes from the source code of the firmware.
- **Depends on the camera:** the stream program differs. The usual stream is `rtsp://thingino:thingino@<camera>:554/ch0`. With raptor it is `rtsps` on port 322. User, password and path can be changed on the web page.
- **Reset:** use `/reset.html` on the camera. It erases all settings, so have the Wi-Fi details ready. The addresses `/x/reset.cgi` and `/x/firmware-reset.cgi` only list the choices.
- **Not checked:** nothing was tried on a camera.

## References

- [Thingino](https://thingino.com/): Home page of the project.
- [Thingino
  source](https://github.com/themactep/thingino-firmware/tree/201e2bcc2a9d2087f0659bd5e6e89b9309f6e6ee):
  The version that was read.
- [Supported
  cameras](https://github.com/themactep/thingino-firmware/blob/201e2bcc2a9d2087f0659bd5e6e89b9309f6e6ee/docs/hardware/supported-hardware.md):
  Check the chip, sensor and radio, not only the name.
