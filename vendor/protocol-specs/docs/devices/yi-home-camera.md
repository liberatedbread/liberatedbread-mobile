# YI Home Camera

> **Status**: Identify-only (untested)
> **Protocol**: WiFi (UDP, PPPP packets)
> **Manufacturer**: YI Technology (Xiaoyi), Kami
> **Manufacturer Status**: Active

## Overview

Home cameras that need the YI Home app and an account. At home, the live video goes straight
from the camera to the phone. The app's commands need a password that only the cloud gives out, so the original firmware
can be found and not controlled. Many models take replacement firmware that gives you RTSP,
ONVIF and MQTT.

Machine-readable spec: `device-specs/devices/yi-home-camera.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, 2.4 GHz WiFi and a YI account |
| Method | The camera reads a QR code from the phone |
| Confidence | medium |

1. Plug in the camera and wait for the voice.
2. In the app, add a camera and enter your WiFi password.
3. Hold the QR code on the phone in front of the camera.

**Factory reset**: hold the reset button for 5 seconds, until the light turns yellow.

**Rebinding to a new network**: reset, then set up again.

## Pairing

The app gets the camera's id from YI's cloud. How it then logs in is not known.

## Protocol

The carrier is the one in [PPPP P2P Cameras](pppp-p2p-camera.md): packets that start with `f1`.
A capture from 2019 shows:

- The camera sends `f1 31` to UDP port 32108 as a broadcast.
- It reports to three servers on UDP port 32100.
- Camera and viewer exchange `f1 41` with an id that starts with `TNPUSAE`, then `f1 42`.
- The picture comes in `f1 d0` packets straight to the viewer, and is probably H.264.

From the app we know the number for moving the camera, `0x4012`, but not the bytes around it.

## Local use with replacement firmware

| Project | For |
|---------|-----|
| [yi-hack-MStar](https://github.com/roleoroleo/yi-hack-MStar) | 1080p models with an MStar chip |
| [yi-hack-Allwinner](https://github.com/roleoroleo/yi-hack-Allwinner), [v2](https://github.com/roleoroleo/yi-hack-Allwinner-v2) | Models with an Allwinner chip |
| [yi-hack-v5](https://github.com/alienatedsec/yi-hack-v5) | Models with a Hi3518E chip |

Check the project's own list first. The wrong firmware can break the camera.

## How sure are we?

**Seen**: the packet types above, from one camera, in a public capture.

**From the app only**: the command numbers, the command layout and login proof, and the cloud addresses.

**Maybe**:

- The capture is from 2019. Newer cameras may differ.
- Ids in other regions probably start with other letters.
- The camera probably answers the usual `f1 30 00 00` search. Nobody recorded that.
- Some models can switch on ONVIF in the app. Which ones, and at which address, is not known.

## References

- [YI Home Camera 3 guide (FCC)](https://fccid.co/api/files/s1/2afib_yys2521_usersmanual_5223533_ebdd17dd1e.pdf)
- [FCC listing of the YI Home Camera 3](https://fccid.co/fcc/2AFIB-YYS2521)
- [yi-hack Home Assistant integration](https://github.com/roleoroleo/yi-hack_ha_integration)
