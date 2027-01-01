# OpenEPaperLink Access Point

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP and WebSocket on port 80)
> **Manufacturer**: OpenEPaperLink community
> **Manufacturer Status**: Active

## Overview

Free firmware for an ESP32 that serves e-paper price tags. Tags call in by radio and fetch
their pictures. You send the pictures over your home network.

For tags that are used over Bluetooth without this access point, see
[ATC_BLE_OEPL](atc-ble-oepl.md) and [Gicisky](gicisky-esl.md).

Machine-readable spec: `device-specs/devices/openepaperlink-ap.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Its own open network and a web page |
| Confidence | medium |

1. Power it and join the network `OpenEPaperLink`. It has no password.
2. Open `/setup` on its address (see the spec), choose your network and save.

**Factory reset**: we found no reset button in the source. If the access point cannot join
its network, it opens its own again.

**Rebinding to a new network**: open `/setup` on the running access point, or wait for its
own network.

## Pairing

None, and there is no login. Anyone on the network can send pictures, and
`GET /get_wifi_config` even answers with your Wi-Fi password. Keep the access point on a
network you trust.

## Protocol

| Request | Use |
|---------|-----|
| `GET /sysinfo` | Versions and hardware |
| `GET /get_ap_config` | Settings, radio state, and whether it can do Bluetooth |
| `GET /get_db` | All tags with battery, temperature and signal |
| `POST /imgupload` | Send a JPEG to a tag |
| `POST /jsonupload` | Send text and shapes to a tag |
| `POST /tag_cmd` | Refresh, scan, flash the light, and some that delete or reset |
| `ws://<address>/ws` | State and tag changes as they happen |

A tag gets its picture at its next check-in, not at once.

## How sure are we?

**Well supported**: this is open software and we read its source.

**Maybe**:

- We have not run it. The `ttl` field is in minutes.
- Access points find each other over UDP port 16033. A client could probably use that to
  find one.

## References

- [OpenEPaperLink](https://github.com/OpenEPaperLink/OpenEPaperLink)
- [OpenEPaperLink wiki](https://github.com/OpenEPaperLink/OpenEPaperLink/wiki)
