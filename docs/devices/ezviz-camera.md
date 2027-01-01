# EZVIZ Camera

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (RTSP), BLE for setup
> **Manufacturer**: EZVIZ (Hikvision)
> **Manufacturer Status**: Active

## Overview

Home cameras and doorbells from Hikvision's consumer brand. They need the EZVIZ app once.
After that, many give live video over RTSP on your own network.

Machine-readable spec: `device-specs/devices/ezviz-camera.yaml`. Where this page and the spec
disagree, the spec wins. Cameras sold as Hikvision are in
[their own page](hikvision-isapi-camera.md).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, 2.4 GHz WiFi and an EZVIZ account |
| Method | EZVIZ app |
| Confidence | medium |

1. Hold the reset button for 5 seconds. The light flashes blue quickly.
2. Scan the code on the label with the app and enter your WiFi password.
3. If RTSP does not answer, look for a local live view switch in the app.

Under the hood the app uses BLE or the camera's own network at `192.168.8.1`. Both are in the
spec. Nobody has used them from another program yet.

**Factory reset**: hold the reset button for 5 seconds while the camera runs.

**Rebinding to a new network**: the same, then set up again.

## Pairing

None. The password for RTSP is the verification code on the label.

## Live video

```text
rtsp://admin:CODE@CAMERA:554/Streaming/Channels/102
```

`102` is the small picture, and is what Home Assistant uses. `101` is probably the main picture.

## BLE setup

Service `0000fccc-0000-1000-8000-00805f9b34fb`. A frame is:

`aa 55`, length, control (2 bytes), sequence, command (2 bytes, low byte first), payload, checksum

The checksum is the sum of all bytes from byte 3, low 8 bits. Encrypted frames use AES-128-CBC.
A local login with secp256k1 gives the key, so the cloud may not be needed.

| Command | Meaning |
|---------|---------|
| `0002` | Version |
| `0202` | List of networks |
| `0203` | Join a network |
| `2007`, `2008` | Local login |
| `0301` to `0303` | **Firmware update** |

## How sure are we?

**Well supported**: RTSP with `admin` and the code, which Home Assistant uses. The reset button
is in EZVIZ's guides.

**From the app's code only**: everything about BLE and the setup network.

**Maybe**:

- Not every model has RTSP. We have no list.
- The secret in the BLE login is probably the verification code.
- The camera may refuse to join WiFi without a token from EZVIZ's cloud.
- There may be an address for recordings. It is only a text inside a library.
- We found no sign of ONVIF in the app. That does not prove that cameras lack it.

## References

- [Home Assistant ezviz integration](https://www.home-assistant.io/integrations/ezviz/)
- [pyEzvizApi](https://github.com/RenierM26/pyEzvizApi)
