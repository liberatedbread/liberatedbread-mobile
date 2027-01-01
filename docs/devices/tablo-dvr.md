# Tablo DVR (legacy)

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Nuvyyo
> **Manufacturer Status**: Active

## Overview

Tablo records antenna TV and serves it on the home network. A client can find it with
one UDP packet, list channels and recordings, and ask for a stream. Port 8885 has no login.

This is about the older, Nuvyyo-made models. The 4th generation is different.

Machine-readable spec: `device-specs/devices/tablo-dvr.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `none` |
| Passphrase protection | not_applicable |
| Confidence | medium |

!!! warning
    Port 8885 has no login. Anyone on the network can use the recorder.

1. Listen on UDP 8882 and broadcast the four letters BnGr to UDP 8881.
2. GET /server/info on port 8885.

## Finding a Tablo

Broadcast `BnGr` to UDP 8881 and listen on 8882. The answer has 140 bytes:

| Bytes | Field |
|-------|-------|
| 0 to 3 | `bNgR` |
| 4 to 67 | Name |
| 68 to 99 | IP address |
| 100 to 119 | Server id |
| 120 to 129 | Type |
| 130 to 139 | Model, such as `dual` or `quad` |

## Requests

`GET /server/info`, `/server/tuners`, `/guide/channels` and `/recordings/…` return
JSON on port 8885. `POST /guide/channels/{id}/watch` returns an HLS address and a token.
Send `POST /player/sessions/{token}/keepalive` to keep the stream and `DELETE /player/sessions/{token}` to end it.

The vendor app uses port 8887 for the same requests and signs each one. The spec has the recipe.

## How sure are we?

- **Well supported:** the discovery packet and the paths, from the app. Port 8885 with no login, from the open client [tut](https://github.com/jessedp/tut).
- **Less sure:** the exact fields of each answer. Read them from your own device.
- **Not checked:** whether some firmware closes port 8885.
- **Not covered:** the 4th-generation Tablo.
