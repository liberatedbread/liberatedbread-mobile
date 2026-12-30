# Cassia Bluetooth Gateways

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN (HTTP)
> **Manufacturer**: Cassia Networks
> **Manufacturer Status**: Active

## Overview

Gateways (E1000, X1000, X2000, S2000) that put Bluetooth Low Energy on the network. A program can
scan, connect, read, write and listen with plain HTTP.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | high (from the maker's documents, not tried) |

Join the hotspot `cassia-` and six digits (the password is the same as the name), open
the gateway's page (its fixed address is in the spec) and log in as `admin`. Connect the gateway to your network and turn on
**Local RESTful API**, which is off by default. Anyone on the network can then use it, unless you
also turn on the OAuth2 token.

**Factory reset:** hold the reset button for 10 to 15 seconds with the gateway on. This turns the
local API off again.

## Pairing

None with the gateway. It can pair with Bluetooth devices for you.

## Protocol Summary

| Request | Does |
|---|---|
| `GET /gap/nodes?event=1` | Scan, as a stream |
| `POST /gap/nodes/{mac}/connection` | Connect |
| `GET /gatt/nodes/{mac}/services/characteristics/descriptors` | Find handles |
| `GET /gatt/nodes/{mac}/handle/{handle}/value` | Read |
| `GET /gatt/nodes/{mac}/handle/{handle}/value/{hex}` | Write |
| `GET /gatt/nodes?event=1` | Notifications, as a stream |

Writing is a GET as well. Write `0100` to a descriptor to turn on notifications.

See `device-specs/devices/cassia-bluetooth-gateways.yaml` for the full spec.
