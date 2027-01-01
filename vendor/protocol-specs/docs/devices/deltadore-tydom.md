# Delta Dore Tydom gateway

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Delta Dore
> **Manufacturer Status**: Active

## Overview

A home gateway for shutters, heating, lights and the Tyxal alarm. It has a local WebSocket that carries ordinary web requests as text.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `button_pairing`, or the account |
| Confidence | medium |

1. Find the MAC address on the label.
2. Get the gateway password. Either look in your Delta Dore account, or press the gateway's
   button briefly, connect at once without signing in, and send `GET /configs/gateway/password`.
3. GET /mediation/client?mac=<MAC>&appli=1 over HTTPS with a WebSocket upgrade.
4. Open the WebSocket at the same address with the digest answer. The user is the MAC address.
5. Send GET /configs/file, then GET /devices/data.

You need the gateway's MAC address and its password.

## Pairing

A client needs the MAC address and the gateway password. The password stays valid without the cloud, as far as is known.

## Protocol Summary

Each WebSocket message is a complete HTTP/1.1 request as text, with `Content-Length`,
`Content-Type` and `Transac-Id: 0`.

| Request | Use |
|---|---|
| `GET /ping` | Keep the link open |
| `GET /info` | Gateway details |
| `GET /configs/file` | Names of devices |
| `GET /devices/meta` | What each device can do |
| `GET /devices/data` | Values |
| `PUT /devices/{id}/endpoints/{id}/data` | Change a value, `[{"name":"position","value":"50"}]` |
| `PUT /areas/{id}/data` | Change a room |

Through the vendor's server each message starts with an extra byte, `02`. Locally it does not.

## How sure are we?

- **From two open projects:** everything above.
- **Fuzzy:** the meaning of a shutter position. Probably 100 is open, and the other way round for
  an awning. An old comment calls it percent closed.

See `device-specs/devices/deltadore-tydom.yaml` for the full spec.
