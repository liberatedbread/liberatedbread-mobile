# Samsung SmartCam (SNH models)

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP, RTSP)
> **Manufacturer**: Samsung Techwin (later Hanwha Vision)
> **Manufacturer Status**: Shutdown

## Overview

The SmartCam service, website and apps ended on 31 December 2024. The cameras still have
a small web interface for their settings, movement and Wi-Fi, and they stream video on
the home network. A camera can even be set up from new without the app.

The facts come from the [Samsung-SmartCam wiki](https://github.com/SamTheGreatCoder/Samsung-SmartCam/wiki)
and two other projects, which tried an SNH-V6410BN, V6410PN, V6414BN, V6431BN and
P6410BN. This project has not tried them.

Machine-readable spec: `device-specs/devices/samsung-smartcam-snh.yaml`. Where this page
and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Setup AP | Password `smartcam` on every camera; the camera is `192.168.123.1` |
| Passphrase protection | plaintext |
| Confidence | medium (captured from the old app; not replayed) |

1. Join the camera's network. Only one device can join at a time.
2. `GET /information` names the model, and `GET /device/network/aplist` lists networks.
3. `PUT /device/network` sends your network's name, password and security type as XML.
4. On your own network, set the camera's password. It has at most 15 characters.

!!! warning "Do this where nobody else is in range"
    The setup network has the same password on every camera, and your Wi-Fi password
    crosses it as readable text.

**Factory reset**: which button does it is not recorded. A camera that still answers can
be reset with `PUT /stw-cgi-rest/system/factoryreset`.

## Pairing

None in the Bluetooth sense. Every request needs an HTTP Digest sign-in as `admin` with
the camera's password.

## Protocol Summary

Addresses look like `/stw-cgi-rest/<menu>/<submenu>`. `GET` reads JSON such as
`"Channel.0.Gain": 3`; `PUT` sends plain keys with `"Channel": 0`.

| Path | Does |
|------|------|
| `/stw-cgi-rest/system/deviceinfo` | Model, serial number and firmware |
| `/stw-cgi-rest/ptzcontrol/continuous` | Move, until `Pan` 0 and `Tilt` 0 are sent |
| `/stw-cgi-rest/ptzcontrol/preset` | Go to a saved position |
| `/stw-cgi-rest/image/camera` | Night vision and wide dynamic range |
| `/stw-cgi-rest/media/audiooutput` | Speaker volume |

The two projects disagree about which way tilt goes, so nudge the camera first.

**Video**: RTSP profile 4 is 720p H.264 at 15 frames a second, profile 3 is MJPEG. The
path is not recorded. An ONVIF client can ask the camera for it.

## Keeping it safe

The cameras get no more security fixes. Block their internet access; nothing in this
spec needs it.

## References

- [Samsung-SmartCam wiki](https://github.com/SamTheGreatCoder/Samsung-SmartCam/wiki)
- [samsung-smartcam-local](https://github.com/aeonik/samsung-smartcam-local)
- [SamCam](https://github.com/GiveMeTheBits/SamCam)
