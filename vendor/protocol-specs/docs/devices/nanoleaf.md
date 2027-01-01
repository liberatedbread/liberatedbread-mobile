# Nanoleaf Panels, Lines and Wi-Fi Essentials

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi
> **Manufacturer**: Nanoleaf
> **Manufacturer Status**: Active

## Overview

Light panels, lines and Matter-over-Wi-Fi bulbs and strips. The maker documents a local HTTP API on port 16021 that needs a token made by holding a button.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `button_pairing`, `cloud_account` |
| Confidence | medium (not tried by this project) |

**Get a token.** The light must already be on the home network.

1. Panels: hold the power button for 5 to 7 seconds until the light flashes. Essentials: choose Connect to API in the Nanoleaf app.
2. Send create_token within 30 seconds and keep the token.

**Join Wi-Fi with the app.** The Nanoleaf app, or a Matter or HomeKit controller, puts the light on the network. Once it is there the local API needs no cloud.

1. Add the light in the Nanoleaf app or a Matter controller.

## Pairing

None.

## Protocol Summary

Base address: `http://<ip>:16021/api/v1`. All requests but the first carry the token in the path. Panels also stream colour over UDP 60222 and send events.

| Command | Sent | What it does |
|---|---|---|
| `create_token` | `POST /api/v1/new` | Ask for a token. Only works in the 30 seconds after the power button was held. |
| `get_info` | `GET /api/v1/{auth_token}/` | Read everything: name, model, firmware, state, effects and layout. |
| `light_on` | `PUT /api/v1/{auth_token}/state {"on":{"value":true}}` | On. |
| `light_off` | `PUT /api/v1/{auth_token}/state {"on":{"value":false}}` | Off. |
| `set_brightness` | `PUT /api/v1/{auth_token}/state {"brightness":{"value":{level}}}` | Brightness. |
| `set_hue` | `PUT /api/v1/{auth_token}/state {"hue":{"value":{level}}}` | Hue. |
| `set_saturation` | `PUT /api/v1/{auth_token}/state {"sat":{"value":{level}}}` | Saturation. |
| `set_color_temperature` | `PUT /api/v1/{auth_token}/state {"ct":{"value":{level}}}` | White colour temperature. |
| `select_effect` | `PUT /api/v1/{auth_token}/effects {"select":"{name}"}` | Start a stored effect. |
| `identify` | `PUT /api/v1/{auth_token}/identify` | Flash the panels. |
| `delete_token` | `DELETE /api/v1/{auth_token}` | Give up this token. **Advanced.** |

## How sure are we?

Very sure of the HTTP API: it is the maker's own document. Essentials need firmware newer than 3.0.10. The USB part is a short summary.

Not known yet:

- The protocol on port 12566.


See `device-specs/devices/nanoleaf.yaml` for the full spec.
