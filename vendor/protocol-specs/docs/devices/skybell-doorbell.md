# SkyBell Video Doorbell

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP or CoAP during setup), cloud for everything else
> **Manufacturer**: SkyBell Technologies
> **Manufacturer Status**: Active, but the HD app and its cloud closed on 2025-03-03. Only the HD 3.1 cannot move to the newer app

## Overview

Video doorbells that need SkyBell's cloud. Only the setup is local. For something you can use
at home without the cloud, see the [SkyBell Chime](skybell-chime.md).

Machine-readable spec: `device-specs/devices/skybell-doorbell.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, with a SkyBell account |
| Method | SkyBell app, over the doorbell's own network |
| Confidence | medium |

1. Hold the button until the light flashes green, then let go. The light changes between red and
   green for 5 minutes.
2. Follow the app.

**Factory reset**: hold the button. The light blinks green, then red and green, then blue, then
yellow. Let go at yellow. If you let go at blue, the doorbell only restarts. Saved videos are lost.

**Rebinding to a new network**: start setup again.

## Pairing

None.

## Protocol

During setup the doorbell makes a network that starts with `SkyBell_`. Its address is
`192.168.1.1`.

| Request | Models | Meaning |
|---------|--------|---------|
| `GET /ap/info` | Gen5, HTTP port 3030 | Model |
| `GET /ap/scan` | Gen5 | Networks in range |
| `POST /ap/provision` | Gen5 | Join a network, needs an invite from the cloud |
| `/apscan`, `/invite_token`, `/provision` | HD, CoAP port 5683 | The same for older models. Their network starts with `SkybellHD_` |

The requests are not encrypted. Anyone on the setup network could read your WiFi password.

## How sure are we?

**From SkyBell**: buttons, lights, ports, and the end of the HD app.

**From the apps only**: the requests. This project used no doorbell.

**Maybe**:

- Port 3030 may still answer after setup. Nobody has written that down. It is worth a try.
- On HD models, the makers of homebridge-skybell could tell a ring from the size of a
  packet. With the cloud closed, that may be over.
- The exact form of the fixed-address fields is not sure.

## References

- [Device reset](https://support.skybell.com/hc/en-us/articles/203317075-SkyBell-Video-Doorbell-Device-Reset)
- [Ports used](https://support.skybell.com/hc/en-us/articles/28263877611661-Ports-Used)
- [The HD app is retired](https://support.skybell.com/hc/en-us/articles/28647407637261-The-SkyBell-HD-App-Is-Retired)
