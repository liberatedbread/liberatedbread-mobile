# AURALiC Lightning DS Network Streamers

> **Status**: Spec Available. Assembled from public OpenHome/UPnP definitions and third-party reports; not replayed against hardware here.
> **Protocol**: WiFi / Ethernet (SSDP, UPnP SOAP: OpenHome + UPnP AV; Roon Ready and AirPlay sinks)
> **Manufacturer**: AURALiC
> **Manufacturer Status**: Shutdown. Ceased trading September 2025; internet firmware updates confirmed ended 2026-11-24

## Overview

AURALiC's streamers all run one firmware platform, Lightning DS: ARIES, ARIES LE,
ARIES MINI, the G-series ARIES/ALTAIR/VEGA (G1 through G2.2), POLARIS and the S1
units. The platform is built on **OpenHome**, the open UPnP service set Linn
published, and adds the standard UPnP AV renderer, Roon Ready and AirPlay.

Every surface a third-party controller ever used is on the LAN, and none of it
needs an account. That is why these units outlive their maker. What has gone is
the vendor's side: firmware updates, activation/registration and new app
releases.

## What happened, and when

| Date | Event | Source |
|---|---|---|
| early 2025 | Founder stepped down; shipments to US addresses suspended over tariffs | [StereoNET](https://stereonet.com/news/auralic-ceases-trading-effective-immediately) |
| mid-Sept 2025 | Community forum vanished; email went unanswered | [StereoNET](https://stereonet.com/news/auralic-ceases-trading-effective-immediately) |
| 2025-09-25 | StereoNET reports AURALiC ceasing trading "effective immediately" (no official statement) | [StereoNET](https://stereonet.com/news/auralic-ceases-trading-effective-immediately) |
| 2025-09-29 | Roon staff: Roon Ready endpoints keep working; only AURALiC-side RAAT fixes stop | [Roon Community](https://community.roonlabs.com/t/auralic-out-of-business/307251) |
| late 2025 | Owners report activation/registration servers no longer respond (activation was always optional) | [Pinkfish Media](https://pinkfishmedia.net/forum/threads/keeping-my-auralic-streamer-what-actions-to-take.308900/) |
| 2026-02-01 | Aftermath feature: no one officially maintains the software | [SoundStage! Simplifi](https://www.soundstagesimplifi.com/index.php/feature-articles/301-after-auralic) |
| 2026-11-23 | Owner reports AURALiC China offers an offline firmware-upgrade service | [Audiophile Style](https://audiophilestyle.com/forums/topic/71366-official-auralic-forum-thread/page/10/) |
| 2026-11-24 | AURALiC China confirms internet firmware updates are no longer available | [Headphonesty](https://www.headphonesty.com/2026/12/audiophiles-hacking-streamers-hifi-gear-company-collapse/) |
| 2026-11-25 | Support email: RMB 175 per unit to install a model's final firmware (in China), repairs case by case, no warranty, no app updates | [Headphonesty](https://www.headphonesty.com/2026/12/audiophiles-hacking-streamers-hifi-gear-company-collapse/) |

The two November 2026 facts come from one press article. This project read it,
and several of the forum threads, only through search summaries, because those
sites refuse automated fetches. No AURALiC-authored notice was found.

## Hardware

| Property | Value |
|----------|-------|
| Models | ARIES / LE / MINI / FEMTO, ARIES G1–G2.2, ALTAIR G1–G2.1, VEGA G1–G2.2, POLARIS, ARIES S1 / VEGA S1 |
| Radio | Wi-Fi and Ethernet on every model |
| Category | `speaker` |
| Companion apps | Lightning DS (iOS, vendor, frozen); a community Android rebuild; any OpenHome control point (Kazoo, BubbleUPnP, Lumin) |

The original VEGA (2013) is a USB DAC with no network renderer and is out of scope.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes (network join only) |
| Method | `wired` (primary), `device_ui` (G-series front panel), `softap_http` (setup hotspot `AURALiC-Lightning`) |
| Passphrase protection | unknown (hotspot is open) |
| Confidence | low (vendor support text, via summaries) |

No cloud account is involved, so setup still works after the shutdown. The web
page at `http://<unit address>/` (the "Lightning web control interface",
firmware 5.0 onward) handles settings only, including the network. It has no
playback controls.

**Factory reset**: front-panel *SYSTEM > RESET*, erase all user settings, after a
full boot. An ARIES MINI button combination exists but is not transcribed,
because the source was not reliable enough. Firmware is untouched, which now
matters: nothing can reinstall it over the internet.

**Rebinding to a new network**: in place, from the front panel or by plugging in
Ethernet. The old network does not need to be up.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| One client at a time | No (UPnP/OpenHome are multi-controller) |
| Confidence | medium |

There is no authentication on the LAN surface. Network reachability is the
entire access-control model. AURALiC's activation/registration was an online
warranty step that never gated control.

## Protocol Summary

### Discovery

SSDP M-SEARCH to `239.255.255.250:1900` for
`urn:av-openhome-org:service:Product:1` (or
`urn:schemas-upnp-org:device:MediaRenderer:1`). Keep a reply whose description
document names `<manufacturer>AURALiC</manufacturer>`, compared
case-insensitively. Both search targets are shared with other makers.

Two traps:

- **The UPnP port moves.** An open-source bridge that ran a VEGA G2/G2.2 for days
  saw it change every few minutes. Key devices by **UDN**, never cache
  `LOCATION`, and re-run M-SEARCH on a refused connection or HTTP 502.
- **Walk the whole device tree.** The OpenHome services may sit on an embedded
  `urn:av-openhome-org:device:Source:1` device. A unit with storage also runs a
  separate Lightning Server MediaServer device at the same address.

### OpenHome services

| Service | On AURALiC | Basis |
|---|---|---|
| `Product:1` | yes | community app fixtures (ARIES), ALTAIR write-up |
| `Playlist:1` | yes | driven on VEGA G2/G2.2 (Insert, SeekId, Play) |
| `Receiver:1` (Songcast) | advertised, unusable | VEGA G2.2: empty protocol info, SetSender hangs |
| `Volume:1`, `Info:1`, `Time:1` | unverified | needed by Kazoo-class controllers; no public listing |
| `Radio:1` | unverified | generic OpenHome list only |

Read `Product.Attributes` once after discovery. It names the optional services
a product has. For a track URL, use `Playlist.Insert` → `SeekId(NewId)` →
`Play`, the sequence observed to work. Without the SeekId the renderer was seen
to roll back to the first queue entry.

### UPnP AV

`AVTransport:1`, `RenderingControl:1` and `ConnectionManager:1`. Owners describe
an OpenHome mode and a plain UPnP mode. Read the service list rather than
assume both are present at once. Media fetch rules observed on a G2.2:

- serve the media file-shaped (`Content-Length`, `Accept-Ranges`, 206)
- use the FLAC MIME spelling `audio/x-flac`
- expect a short probe read before the real fetch

### SOAP

Standard UPnP 1.0. POST to the service's `controlURL` on the `LOCATION` host and
port, with `SOAPACTION: "<serviceType>#<Action>"`. Arguments are unqualified
child elements of the action element.

```xml
<u:SetStandby xmlns:u="urn:av-openhome-org:service:Product:1">
<Value>false</Value>
</u:SetStandby>
```

That call wakes the unit. Roon cannot wake these units from standby, so send it
before a Roon session.

### The vendor app's own surface (bounded)

Lightning DS is an OpenHome control point plus two vendor extension services. A
community rebuild of the app names them `HardwareConfig` (type
`urn:av-openhome-org:service:HardwareConfig:1`) and `ServerConfig` (for the
on-device Lightning Server). That rebuild says it recovered the vocabulary from
the vendor APK, so this spec takes only the wire-visible service names and does
not transcribe their actions. A unit's own SCPD publishes them. The same source
says TIDAL and Qobuz tracks are queued as `Streaming://TIDAL?…` or
`Streaming://Qobuz?…` URIs, which the device resolves with its stored login.
Those integrations depend on third-party APIs that frozen firmware cannot follow.

A community SSH unlock over the LAN was reported in December 2026. Its details
are deliberately unpublished and are not documented here.

## Tools Used

- [ ] None on hardware yet. A descriptor, the SCPDs and one SSDP reply from a real unit
  (UDN placeholdered) would settle most of the open questions.

## References

- [StereoNET: AURALiC Ceases Trading Effective Immediately](https://stereonet.com/news/auralic-ceases-trading-effective-immediately)
- [Headphonesty, December 2026](https://www.headphonesty.com/2026/12/audiophiles-hacking-streamers-hifi-gear-company-collapse/)
- [AppleMusic-OpenHome CHANGELOG](https://github.com/dxdxdxlm123/AppleMusic-OpenHome/blob/main/CHANGELOG.md): observed VEGA behaviour
- [LightningDS-Modern-Android](https://github.com/NonSpecific44/LightningDS-Modern-Android): community controller rebuild
- [openhomedevice](https://github.com/bazwilliams/openhomedevice) and the [Home Assistant OpenHome integration](https://www.home-assistant.io/integrations/openhome/)
- [OpenHome Av:Developer](http://wiki.openhome.org/wiki/Av:Developer): the service definitions

See `device-specs/devices/auralic-lightning-streamer.yaml` for the full machine-readable spec.
