# IKEA DIRIGERA hub (E2003, E2315)

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN (HTTPS JSON and WebSocket)
> **Manufacturer**: IKEA of Sweden
> **Manufacturer Status**: Active

## Overview

IKEA's current smart home hub. It joins Zigbee and Thread devices to the home network. Its local API is JSON over HTTPS, and it sends changes over a WebSocket. A client links once with a press of the hub's button. IKEA does not document this API.

The older TRÅDFRI gateway is different: see [IKEA TRÅDFRI gateway](ikea-tradfri-gateway.md).

The machine-readable spec is `device-specs/devices/ikea-dirigera.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Types | E2003, E2315 |
| Network | Ethernet |
| Found by | mDNS `_ihsp._tcp` |
| Port | 8443, self-signed certificate |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `button_pairing` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Ask for a code, press the hub's button, swap the code for a token. The token does not seem to run out.

1. Connect the hub to the router by Ethernet and to power.
2. Make a code verifier and call authorize with its SHA-256. JSON with a code.
3. Press the action button under the hub.
4. Call get_token with the code and the verifier. JSON with access_token.

**Factory reset:** A pinhole under the hub. Deletes everything on the hub, with every linked client and device.

Pin in the pinhole (source: IKEA DIRIGERA manual AA-2641279-1, Factory resetting):

1. Push a pin into the pinhole under the hub until the lights go off.
2. Wait. The middle light blinks red 4 times.

**Rebinding:** Plug it into the new router. The token stays good. Find the new address by mDNS.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer` |
| Bonding | required |
| Confidence | medium |

The button press proves that someone is at the hub.

## Protocol Summary

Send `Authorization: Bearer <token>` with every request. To change a device, PATCH it with a list holding one object, for example `[{"attributes":{"isOn":true}}]`. Only send attributes named in the device's `canReceive` list.

Live changes come from `wss://<hub>:8443/v1` with the same header.

| Command | Message | What it does |
|---------|---------|--------------|
| `authorize` | `GET /v1/oauth/authorize` | Start linking. The reply holds a code. |
| `get_token` | `POST /v1/oauth/token` | Finish linking after the hub's button was pressed. |
| `get_home` | `GET /v1/home` | Everything the hub knows: devices, rooms, scenes and more. |
| `get_devices` | `GET /v1/devices` | All devices, as a list. |
| `get_device` | `GET /v1/devices/{id}` | One device. |
| `get_hub_status` | `GET /v1/hub/status` | State of the hub and its firmware update. |
| `get_rooms` | `GET /v1/rooms` | All rooms. |
| `get_scenes` | `GET /v1/scenes` | All scenes. |
| `get_users` | `GET /v1/users` | Clients that are linked to the hub. |
| `turn_on` | `PATCH /v1/devices/{id}` | Switch a light or plug on. |
| `turn_off` | `PATCH /v1/devices/{id}` | Switch a light or plug off. |
| `set_light_level` | `PATCH /v1/devices/{id}` | Brightness of a light. |
| `set_color_temperature` | `PATCH /v1/devices/{id}` | White temperature of a light. |
| `set_color` | `PATCH /v1/devices/{id}` | Color of a light. |
| `set_startup` | `PATCH /v1/devices/{id}` | What a light or plug does when the power comes back. |
| `set_blind_position` | `PATCH /v1/devices/{id}` | Move a blind. **Advanced.** |
| `set_blind_state` | `PATCH /v1/devices/{id}` | Run or stop a blind. **Advanced.** |
| `set_fan_mode` | `PATCH /v1/devices/{id}` | Air purifier mode. |
| `set_fan_speed` | `PATCH /v1/devices/{id}` | Air purifier speed. |
| `set_child_lock` | `PATCH /v1/devices/{id}` | Lock the buttons of an air purifier. |
| `set_status_light` | `PATCH /v1/devices/{id}` | Turn a device's own lamp on or off. |
| `trigger_scene` | `POST /v1/scenes/{scene_id}/trigger` | Run a scene. |
| `undo_scene` | `POST /v1/scenes/{scene_id}/undo` | Put things back after a scene. |
| `delete_device` | `DELETE /v1/devices/{id}` | Remove a device from the hub. **Advanced.** |

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Linking, reading, lights, plugs, blinds, air purifiers and events. An open client has them, and the vendor app uses the same paths.
- The reset steps, from IKEA's manual.

**Maybe**

- The app-only paths in the spec. They were read from the app, without their bodies.
- The units of power, energy and filter times.
- Which end of a blind is 0.

**Not known**

- Whether the token ends by itself.
- The units of power, energy and filter times.
- Which end of a blind is 0.
- The bodies of the app-only calls.

## References

- [Leggin/dirigera](https://github.com/Leggin/dirigera)
- [dirigera_platform](https://github.com/sanjoyg/dirigera_platform)
- [DIRIGERA manual](https://www.ikea.com/us/en/manuals/dirigera-hub-for-smart-products-white-smart__AA-2641279-1-100.pdf)
