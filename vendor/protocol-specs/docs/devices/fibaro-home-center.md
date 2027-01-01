# Fibaro Home Center and Nice Yubii Home hubs

> **Status**: Spec Available (untested)
> **Protocol**: LAN (HTTP)
> **Manufacturer**: Fibar Group
> **Manufacturer Status**: Active

## Overview

Z-Wave hubs from Fibaro and Nice with a local REST API. A client can read devices, switch them, start
scenes and wait for changes without the cloud.

The hub can unlock doors and turn off an alarm. Give the client a user with few rights.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired`, `softap_http` |
| Confidence | medium (not tried by this project) |

Connect the hub to the router by cable, or join its setup network. The first login is admin with password admin. Change it at once.

## Pairing

None. Use a user name and password of the hub. A new hub has `admin` and `admin`; change it at once.

## Protocol Summary

Plain HTTP with Basic login and JSON.

| Request | Use |
|---|---|
| `GET /api/devices` | Devices and their state |
| `POST /api/devices/{id}/action/turnOn` with `{"args":[]}` | Call an action |
| `GET /api/rooms`, `/api/scenes` | Rooms and scenes |
| `PUT /api/scenes/{id}/execute` with `{"args":{}}` | Start a scene |
| `GET /api/refreshStates?last=0` | Wait for changes |
| `GET /api/settings/info` | Hub information |

See `device-specs/devices/fibaro-home-center.yaml` for the full spec.

## How sure are we?

The device, room, scene, settings and weather paths and the device action are in the maker's own document
and in its app. The login check, the wait for changes, scene start and alarm paths were read in the app only. Nothing was tried on a hub.

## References

- [Home Center 3 quick start guide](https://manuals.fibaro.com/content/manuals/en/FGHC3-001/FGHC3-S-v1.0.pdf)
- [FIBARO REST API](https://manuals.fibaro.com/content/other/FIBARO_System_REST_API.pdf)
- [pyfibaro](https://github.com/rappenze/pyfibaro)
- [Home Assistant Fibaro](https://www.home-assistant.io/integrations/fibaro/)
