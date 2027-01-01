# GARDENA smart Gateway

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: GARDENA (Husqvarna)
> **Manufacturer Status**: Active

## Overview

The gateway has a local WebSocket on port 8443. With the password from its label you can read every smart garden device, open valves, switch plugs and park mowers, without the cloud.

The interface is off at first. Turn on **Local API** in the web page of the gateway.

## Hardware

| Property | Value |
|---|---|
| Network | Wi-Fi or Ethernet, and an 868 MHz radio for the garden devices |
| Port | 8443, TLS with its own certificate |
| Port | 8443 |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `cloud_account` |
| Passphrase protection | unknown |
| Confidence | medium |

Port 8443 stays closed until you turn on Local API. Firmware 10.10.0 and 10.14.1 have the service. The first version is not known.

1. Set the gateway up in the GARDENA app, and add the garden devices.
2. Open the web page of the gateway, sign in and turn on Local API.
3. Read the ID on the back of the gateway. Its first 8 characters are the local password.
4. Open a WebSocket to port 8443 with the user _ and that password. Expect: The connection opens.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

HTTP Basic login with the user _ (an underscore) and the first 8 characters of the ID on the back of the gateway.

## Protocol Summary

| Action | Message |
|---|---|
| List the devices of the first generation with all their values. | `[{"entity":{"path":"devices","service":"lemonbeatd"},"op":"read","request_id":"{request_id}"}]` |
| List the devices of the second generation with all their values. | `[{"entity":{"path":"devices","service":"lwm2mserver"},"op":"read","request_id":"{request_id}"}]` |
| Open a valve for some time (first generation). | `[{"entity":{"path":"lemonbeat/0/watering_timer_{valve}","service":"lemonbeatd","device":"{device_id}"},"op":"write","payload":{"vi":{seconds}},"request_id":"{request_id}"}]` |
| Close a valve (first generation). | `[{"entity":{"path":"lemonbeat/0/watering_timer_{valve}","service":"lemonbeatd","device":"{device_id}"},"op":"write","payload":{"vi":0},"request_id":"{request_id}"}]` |
| Open a valve for some time (second generation). | `[{"entity":{"path":"actuator/{valve}/start","service":"lwm2mserver","device":"{device_id}"},"op":"execute","payload":{"as":["0='18',1='{seconds}'"]},"request_id":"{request_id}"}]` |
| Close a valve (second generation). | `[{"entity":{"path":"actuator/{valve}/stop","service":"lwm2mserver","device":"{device_id}"},"op":"execute","payload":{"as":["0='18'"]},"request_id":"{request_id}"}]` |
| Close every valve of a device (second generation). | `[{"entity":{"path":"sg_common/0/stop_all_actuators","service":"lwm2mserver","device":"{device_id}"},"op":"execute","payload":{"as":["0='18'"]},"request_id":"{request_id}"}]` |
| Turn the smart Power Adapter on for some time. | `[{"entity":{"path":"lemonbeat/0/power_timer","service":"lemonbeatd","device":"{device_id}"},"op":"write","payload":{"vi":{seconds}},"request_id":"{request_id}"}]` |
| Turn the smart Power Adapter off. | `[{"entity":{"path":"lemonbeat/0/power_timer","service":"lemonbeatd","device":"{device_id}"},"op":"write","payload":{"vi":0},"request_id":"{request_id}"}]` |
| Start mowing for some time (SILENO, first generation without LONA). | `[{"entity":{"path":"lemonbeat/0/mower_timer","service":"lemonbeatd","device":"{device_id}"},"op":"write","payload":{"vi":{seconds}},"request_id":"{request_id}"}]` |
| Park until further notice (first generation). | `[{"entity":{"path":"lemonbeat/0/action_paused_until_1","service":"lemonbeatd","device":"{device_id}"},"op":"write","payload":{"vo":"+gcMHxYA"},"request_id":"{request_id}"}]` |
| Start mowing for some time (second generation). | `[{"entity":{"path":"smart_system_mower_api/0/manual_start","service":"lwm2mserver","device":"{device_id}"},"op":"execute","payload":{"as":["0='{seconds}'"]},"request_id":"{request_id}"}]` |
| Park until further notice (second generation). | `[{"entity":{"path":"smart_system_mower_api/0/park_until_further_notice","service":"lwm2mserver","device":"{device_id}"},"op":"execute","request_id":"{request_id}"}]` |
| Stop the mower where it is (second generation). | `[{"entity":{"path":"mower_app/0/pause","service":"lwm2mserver","device":"{device_id}"},"op":"execute","request_id":"{request_id}"}]` |

See `device-specs/devices/gardena-smart-gateway.yaml` for every field.

## How sure are we?

Well supported:

- The login and the message format. The library comes from GARDENA.
- Valve, plug and mower requests for the listed models.

Maybes:

- The first firmware that works. 10.10.0 is the oldest we looked at.
- The units of light and soil moisture.

Still unknown:

- The first firmware with the local interface.
- The unit of the light and soil values. The library gives them as they are.
- How to reset the gateway.

## References

- [cloudless-garden/gardena-smart-local-api](https://github.com/cloudless-garden/gardena-smart-local-api)
