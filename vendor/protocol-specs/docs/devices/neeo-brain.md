# NEEO Brain

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi/Ethernet, HTTP with JSON on port 3000
> **Integration**: Identify-only for generic clients. All commands are documented for a dedicated client
> **Manufacturer**: NEEO (bought by Control4)
> **Manufacturer Status**: Shut down, cloud closed around early 2021

## Overview

The Brain is the hub behind the NEEO remote. It sends infrared and controls
Wi-Fi and Z-Wave devices. Its local API has no password, so a Brain that was
set up before the cloud closed can still be used. The contract is in
[`neeo-brain.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/neeo-brain.yaml).

!!! warning "Do not reset a working Brain"

    Setup used the vendor's app and cloud. We do not know whether a wiped Brain
    can be set up again.

## Find it

Look for `_neeo._tcp.local.` on mDNS. The TXT key `hon` holds the name
`NEEO-xxxxxxxx`. It can take up to five minutes to appear. The host name
`NEEO-xxxxxxxx.local` may also work.

## Use it

All controls are plain `GET` requests.

| Goal | Path |
|---|---|
| Read the whole setup | `/v1/projects/home` |
| Read one room | `/v1/projects/home/rooms/{room}` |
| What is running | `/v1/projects/home/activescenariokeys` |
| Start a recipe | `/v1/projects/home/rooms/{room}/recipes/{recipe}/execute` |
| Turn a scenario off | `/v1/projects/home/rooms/{room}/scenarios/{scenario}/poweroff` |
| Press one button | `/v1/projects/home/rooms/{room}/devices/{device}/macros/{macro}/trigger` |

Take the keys from the first request. Rooms, devices, recipes and macros are
maps keyed by id, not lists.

The Brain can also post events to one address of yours: `POST
/v1/forwardactions` with `host`, `port` and `path`. It remembers only one
target, so setting yours removes the one before.

## More of the API

| Goal | Path |
|---|---|
| Network / firmware identity | `/systeminfo` (or `/v1/systeminfo`) |
| Is it set up? | `/v1/projects/home/configured` |
| Remote's bound room | `/v1/projects/home/controllerRoomName` |
| Last setup change (poll for edits) | `/v1/projects/home/lastchange` |
| Emit an IR code | `/irblaster/send_ir?code=sendir,…` |
| Register an SDK device adapter | `POST /v1/api/registerSdkDeviceAdapter` |

**Finding it without mDNS:** sweep the `/24` and `GET /systeminfo` on each host; the
Brain's own web pages sit on port **3200** (`/eui/`, `/iui/`) and a rescue service on port
**80** (the main API is on 3000). The `_neeo._tcp` TXT record carries `hon` (host
name), `rel` (release), `reg` (region) and `upd` (date of the last update).

**Secrets:** Wi-Fi join and account data are sent OpenPGP-encrypted to the key
from `GET /v1/secure/pubkey`, with the header `X-NEEO-Secure: true` — ordinary control
stays plain HTTP. During a firmware update the API returns **503** and emits
Socket.IO `fw:updating` events; treat 503 as "busy", not a failure.

!!! note "Not a Logitech product"

    NEEO was an independent Swiss company. Control4 bought it in 2019.

## How sure are we?

- **Well supported:** discovery, paths and field names. They come from the source code of the openHAB binding, which worked with real Brains. We did not run them.
- **Fuzzy:** the closing date of the cloud, the unit of `estimatedDuration`, and the hardware notes from the community.
- **Not known:** whether setup after a reset is still possible.

## References

- [openHAB NEEO binding](https://www.openhab.org/addons/bindings/neeo/)
- [NEEO SDK](https://neeoinc.github.io/neeo-sdk/)
- [NEEO Z-Wave user documentation](https://products.z-wavealliance.org/wp-content/uploads/products/50946/NEEO_ZWave-User-Documentation_final_V4.pdf)
