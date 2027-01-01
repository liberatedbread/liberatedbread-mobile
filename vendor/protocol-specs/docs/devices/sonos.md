# Sonos speakers, soundbars and amplifiers

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi/LAN. UPnP (SOAP) on port 1400, and a JSON API on port 1443
> **Integration**: Volume, mute and play state. Play, pause and skip
> **Manufacturer**: Sonos
> **Manufacturer Status**: Active

## Overview

Sonos players can be controlled on the local network without the cloud. Sonos
documents only its cloud API, so this spec describes what its apps do. The
contract is in
[`sonos.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/sonos.yaml).

Owners of current systems can turn UPnP off in the Sonos app. If port 1400 does
not respond to control, look there first.

## Find a player

Send an SSDP search for `urn:schemas-upnp-org:device:ZonePlayer:1`, or look for
`_sonos._tcp` on mDNS. The description file is at
`http://<player>:1400/xml/device_description.xml`. It lists every service with
its control address. The mDNS TXT key `location` holds its address, and `sslport`
the port of the JSON API.

## Control over UPnP

| Goal | Service | Action |
|---|---|---|
| Volume | RenderingControl | `GetVolume`, `SetVolume` |
| Mute | RenderingControl | `GetMute`, `SetMute` |
| Play state | AVTransport | `GetTransportInfo` |
| Play, pause, skip | AVTransport | `Play`, `Pause`, `Next`, `Previous` |
| Rooms and groups | ZoneGroupTopology | `GetZoneGroupState` |
| Room name | DeviceProperties | `GetZoneAttributes` |

Volume belongs to one player. Playback belongs to the group, so send play and
pause to the group's coordinator.

Raise the volume in small steps. A jump can be very loud.

## JSON API on port 1443

Newer players also have a JSON API over HTTPS and WebSocket. Commands have the
same names as in the public cloud API. It wants a key in `X-Sonos-Api-Key`. We
do not know which keys work apart from the ones built into the apps, and we do
not publish those.

## How sure are we?

- **Fairly sure:** discovery, service names, action names and port 1400. All of them are in the vendor's own apps. We did not run them on a player.
- **Fairly sure:** `Play`, `Pause`, `Next`, `Previous` and the control addresses. They come from the community list below.
- **Fuzzy:** the JSON API. Paths and frames come from the app, and the login is open.
- **Fuzzy:** Bluetooth. We list the ids for players and for the Ace headphones, but not what to send.
- **Missing:** setup and factory reset steps.

## References

- [Sonos Control API](https://docs.sonos.com/docs/control) (cloud)
- [sonos-api-docs](https://sonos.svrooij.io/), a community list of every UPnP action
- [SoCo](https://github.com/SoCo/SoCo)
