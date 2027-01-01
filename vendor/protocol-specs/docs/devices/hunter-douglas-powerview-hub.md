# Hunter Douglas PowerView Hub and Gateway

> **Status**: Spec Available (untested)
> **Protocol**: LAN HTTP, and RS-232 on the hub
> **Manufacturer**: Hunter Douglas

## Overview

The PowerView Hub (Generation 2) and Gateway (Generation 3) answer plain HTTP on
the home network without a login. A client can list shades, rooms and scenes, and
move shades.

## Initial Setup

Set the hub up in the PowerView app. Then find it with mDNS: `_powerview._tcp`
for the hub, `_powerview-g3._tcp` for the gateway.

**Factory reset**: not recorded.

## Protocol Summary

Generation 2:

| Call | Use |
|------|-----|
| `GET /api/shades/` | List shades |
| `PUT /api/shades/{id}` | Move a shade. 65535 is open |
| `GET /api/scenes/` | List scenes |
| `GET /api/scenes?sceneId={id}` | Run a scene |
| `GET /api/rooms/` | List rooms |
| `GET /api/fwversion/` | Firmware |

Generation 3 has other paths, such as `GET /gateway` and
`POST /home/shades/exec`, which passes a Bluetooth frame on to shades.

The Gen 2 hub also has a serial port at 9600 baud. `?SL` lists the scenes and
`?SE 123` runs one.

## How sure are we?

- **Well supported**: the Generation 2 calls. The app and open clients use them.
- **From a Hunter Douglas document**: the serial port.
- **Maybe**: that the gateway encrypts frames sent through `/home/shades/exec`. The app
  sends them there unencrypted.
- **Unknown**: the Generation 3 shade and scene lists.

## References

- [sander76/aio-powerview-api](https://github.com/sander76/aio-powerview-api)
- [jlaur/hdpowerview-doc](https://github.com/jlaur/hdpowerview-doc)
- [Home Assistant: Hunter Douglas PowerView](https://www.home-assistant.io/integrations/hunterdouglas_powerview/)

See `device-specs/devices/hunter-douglas-powerview-hub.yaml` for the full spec.
