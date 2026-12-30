# Arlo Cameras With Your Own Base Station

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi
> **Manufacturer**: Arlo
> **Manufacturer Status**: Active

## Overview

Arlo battery cameras such as the Pro 2 talk to a base station. A computer that takes the
base station's place gets live video, motion alerts and battery level without Arlo's
cloud. It has to stay on; a phone cannot do this alone.

The video has no password and no encryption, so give the cameras a network of their own.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wps` |
| Confidence | low (from an open source project, not tried) |

1. Run a 2.4 GHz access point with WPA2 and WPS, and make your computer its default gateway.
2. Listen on TCP port 4000 (4100 for the audio doorbell).
3. Start WPS on the access point, then press **Sync** on the camera.

You can also give the access point the same name, key and channel as your existing Arlo
base station and unplug the original. To go back, sync the camera with the Arlo base
station again. No reset was found for the camera itself.

## Pairing

Joining the Wi-Fi network with the Sync button is the only check.

## Protocol Summary

Each message is `L:`, the length of the JSON, a space, and the JSON. The other side answers
with `{"Type":"response","ID":<same>,"Response":"Ack"}`. The camera sends `registration`,
`status` and `alert` messages. The base station sends `statusRequest` and `registerSet`.

Video is at `rtsp://<camera>/live`, port 554, or 555 on 4K cameras. The client must send
RTCP receiver reports, or the camera ends the stream after a few seconds.

See `device-specs/devices/arlo-pro-base-station-cameras.yaml` for the full spec.
