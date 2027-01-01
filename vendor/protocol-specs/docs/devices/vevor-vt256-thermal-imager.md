# Vevor VT256 Thermal Imager (Hti-Xintai HT-W01)

> **Status**: Research (protocol recovered from app decompile; untested against hardware)
> **Protocol**: WiFi (device-hosted AP; RTSP + raw TCP + UDP)
> **Manufacturer**: Vevor (brand); OEM Dongguan Xintai Instrument Co., Ltd. (Hti-Xintai / HTI)
> **Manufacturer Status**: Active (protocol closed; no cloud dependency)

## Overview

> **Check your hardware first.** This page describes the Hti-Xintai HT-W01, a
> Wi-Fi camera. The vendor manual for the Vevor YXP160 / YXP256 / VT256 describes
> a module that plugs into the phone (USB Type-C, or Lightning for the VT256 on
> iOS) and has no Wi-Fi. A unit labelled VT256 probably does not speak this
> protocol.

The HT-W01 is a 256x192 phone thermal imager driven by Hti's "W01" app. Earlier
versions of this page called the VT256 a rebadge of it because of an app QR code
on a Vevor product page. That page names its product as model HT-203U with a
Type-C interface, and the QR leads to Hti's general app list, not to the W01 app.
Which OEM model the VT256 really is has not been established. Only Vevor's
support FAQ and web listings suggest that a Vevor-branded Wi-Fi unit exists.

The HT-W01 is also NOT the Infiray/Xinfrared P2 Pro that shares its headline
specs — the P2 Pro is USB/UVC with mature FOSS drivers; this one is a Wi-Fi
device with its own simple protocol, documented here for the first time.

The camera is permanently its own Wi-Fi access point; the phone joins it. All
three channels (video, command, raw thermal data) are unauthenticated and fully
local — there is no cloud in the picture at all.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | Hti-Xintai HT-W01 (the Vevor VT256, YXP160 and YXP256 are USB modules per their manual) |
| Detector | VOx uncooled microbolometer, 256x192 @ 12 um, 8-14 um, <=25 Hz, NETD <=50 mK |
| Visible camera | 640x480, PIP/fusion rendered on-device |
| Temperature range | -20..550 C (Small range -20..120, Large range 120..550) |
| Radio | Wi-Fi AP in the camera (2.4 GHz; channel configurable 1-8 or auto) |
| FCC ID | Possibly 2AVBO-HTW1 (Xintai "Thermal Imager Camera", 2.4 GHz, granted 2024-01-24); match inferred from the ID suffix, unverified, no public exhibits |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No provisioning — the camera IS the access point |
| Method | `none` (client joins the device's AP) |
| Setup AP / advertised name | `HT-W01-*` |
| Passphrase protection | not_applicable (AP passphrase reported as the constant `12345678`, unverified) |
| Confidence | low (web listings + FAQ for the SSID and passphrase, app analysis for the address; not replayed) |

Power the camera, join `HT-W01-*` with passphrase `12345678`, reach it at
`192.168.1.10`. Note the phone loses internet access while joined to the
camera — that is expected, not a failure. The SSID and passphrase
come from web listings and Vevor's FAQ; neither was found in the app, and the
VT256 manual mentions no Wi-Fi.

**Factory reset**: not fully established. The command protocol carries a
`ResetConfig` action (0x00, resets stored configuration) and a `RestartDevice`
action (0x02, reboots). Whether `ResetConfig` also restores the AP
SSID/passphrase, and whether a hardware-button reset exists, is unknown.
Confidence: low.

**Rebinding to a new network**: not applicable — the camera never joins a home
network. A new phone just joins the same `HT-W01-*` AP.

## Protocol Summary

All channels terminate at the camera's fixed address `192.168.1.10`:

| Channel | Transport | Endpoint |
|---------|-----------|----------|
| Video (visible+thermal composite, H.264) | RTSP | `rtsp://192.168.1.10:654/test.264` |
| Command/config | TCP | `192.168.1.10:8080` |
| Raw thermal + temperature frames | UDP | `192.168.1.10:8888` (client binds local 8090) |

The RTSP stream is plain and unauthenticated — VLC or FFmpeg open it as-is.

### Command frame (TCP 8080)

Fixed layout, 25 bytes of overhead plus the data unit:

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 1 | Magic `0xFB` |
| 1 | 4 | Length, little-endian u32 = total frame size − 3 |
| 5 | 1 | Command type (see below) |
| 6 | 17 | Reserved (app sends zeros) |
| 23 | N | Data unit |
| 23+N | 2 | CRC-16 (poly 0x1021, init 0x0000, no reflection, no final XOR) over bytes 1..(size−3), appended **low byte first** |

Command types: `0x31` heartbeat (data unit: 1-byte incrementing counter),
`0x33` GET_PARAM (`[paramId]`), `0x34` SET_PARAM (`[paramId, value...]`),
`0x35` ACTION (`[actionId, value...]`). Status codes in replies: `0x00`
SUCCESS, `0x1F` POST_CMS, `0x33` ERROR_PARAM, `0x44` ERROR_CRC, `0xFD`
UNKNOWN_CMD.

In a reply, byte 6 is the status, byte 23 echoes the parameter or action id, and
the value starts at byte 24. The heartbeat reply (the app sends one heartbeat per
1000 ms by default) instead carries battery state: byte 23 is the level (0 empty,
1 low, 2 half, 3 reduced, 4 full) and byte 24 is charging (0 not charging,
1 charging, 2 fully charged). The version-info reply is UTF-8 text from byte 24
up to the CRC.

Parameter ids: `1` palette, `3` measuring range (0=Large 120..550 C, 1=Small
−20..120 C), `4` emissivity (value = emissivity×100), `6` reflect-temp
(deprecated), `8` distance (2-byte LE, metres×100; app range 0.25–30.00 m), `9` brightness,
`10` contrast, `11` TNR (deprecated), `12` SNR, `13` DE, `15` boot-5-minutes,
`16` version info, `17` Wi-Fi channel (0=auto, 1-8).

Palette values: 1 white-hot, 3 sepia, 4 ironbow, 5 rainbow, 6 night, 7 aurora,
8 red-hot, 9 jungle, 10 medical, 11 black-hot.

Action ids: `0x00` ResetConfig, `0x01` RefreshShutter (FFC), `0x02`
RestartDevice, `0x0A`–`0x11` factory-mode calibration points (do not send).

#### Command: Set palette to white-hot (worked example)

**Request** (complete wire frame; every command frame in the spec YAML is
byte-exact in this form):

```
fb 18 00 00 00 34 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 01 01 43 a0
```

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 1 | `fb` magic |
| 1 | 4 | `18 00 00 00` = length 24 = 27 − 3 |
| 5 | 1 | `34` SET_PARAM |
| 6 | 17 | zeros |
| 23 | 1 | `01` param id: palette |
| 24 | 1 | `01` value: white-hot |
| 25 | 2 | `43 a0` CRC-16, low byte first |

### Thermal data stream (UDP 8888)

Frames are delimited by 2-byte marker pairs: thermal image frames open with
`FB FC` and close with `FC FB`; temperature frames open with `FB FE` and close
with `FE FB`. The thermal matrix is 256x192, two bytes per pixel, and each frame
is split across two datagrams of 49163 bytes:

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 2 | Opening marker |
| 2 | 2 | Not read by the app; meaning unknown |
| 4 | 4 | Frame number (same in both parts) |
| 8 | 1 | Part index, 1 or 2 |
| 9 | 49152 | Payload |
| 49161 | 2 | Closing marker |

Join parts 1 and 2 with the same frame number to get 98304 bytes. In temperature
frames each pixel is an unsigned 16-bit little-endian value, and
°C = raw / 64 − 273.15. Thermal image frames are packed YUV 4:2:2 picture data,
not sensor counts; the component order is not established.

When it opens the socket the app sends the ASCII text `Android Client Prepared`
to port 8888. Whether the camera requires it is unknown.

## Tools Used

- [x] jadx (decompile of `com.htimeter.w01` v1.1.4, sha256
      `219010668b155e5bd125cd7e0c17376ecc8b58d21256b3669c38adfb7183e477`,
      from Hti's official download page)
- [x] Python scratch re-implementation of the frame encoder (generated the
      byte-exact example frames; not yet replayed against hardware)
- [ ] Wireshark / packet capture — the needed next step to promote all
      `reported` facts to `confirmed` and to establish the YUV component order of the image frames

## References

- [Hti HT-W01 product page (OEM)](https://hti-instrument.com/products/ht-w01-wifi-thermal-imaging-camera-256-192)
- [Hti app download page — official APK source](https://htimeter.m.icoc.me/h-col-103.html)
- [Vevor support FAQ (names the W01 app and Wi-Fi; conflicts with the VT256 manual)](https://www.vevor.com/goods/faq/inquiry?goodSn=KDSRCXY2561956M8NV0)
- [manuals.plus listing for the YXP160/YXP256/VT256 manual (describes a USB module)](https://manuals.plus/asin/B0FV77VZP9)
- [LeoDJ/P2Pro-Viewer — the OTHER 256x192 imager family (not this device)](https://github.com/LeoDJ/P2Pro-Viewer)

## Contributors

- Liberated Bread research agent — initial research and protocol recovery (2026-08-19)
