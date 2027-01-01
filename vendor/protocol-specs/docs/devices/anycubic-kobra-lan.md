# Anycubic Kobra printers (LAN mode)

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi, MQTT over TLS
> **Manufacturer**: Anycubic
> **Manufacturer Status**: Active

## Overview

Kobra 3D printers with Wi-Fi. With LAN mode on, the printer can be watched and controlled on the
home network with no account.

A printer gets hot. Do not heat it or go on with a print from afar unless someone can see it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `device_ui` |
| Switch | LAN mode in the printer menu |
| Ports | 18910 login, 9883 messages, 18088 camera |
| Confidence | medium (not tried by this project) |

Put the printer on Wi-Fi and turn on LAN mode. The client then asks port 18910 for a token and
trades it for a broker login. The spec lists each step.

LAN mode cuts the printer off from the Anycubic cloud.

## Pairing

None. Anyone on the network can get the login, so use a network you trust.

## Protocol Summary

The printer runs an MQTT broker on port 9883 with TLS.

| Use | Topic |
|---|---|
| Send | `anycubic/anycubicCloud/v1/web/printer/{model}/{device}/{type}` |
| State | `anycubic/anycubicCloud/v1/printer/public/{model}/{device}/{type}/report` |

Messages are JSON with `type`, `action`, `timestamp`, `msgid` and `data`. Send type `info`, action
`query` to get the temperatures, progress and time left. The temperature type is spelled
`tempature`.

See `device-specs/devices/anycubic-kobra-lan.yaml` for the full spec.

## How sure are we?

Two open projects agree on the login and the topics, and their authors used real printers. Users
also reported a Kobra 3 V2 and a Kobra 4. The Kobra 2 family has an older login that is not described
here.

The filament box's `setDry` action heats the box, so it is marked advanced. Its temperature and time
limits in the spec are our own cautious choice.

## References

- [anycubic_ha_local](https://github.com/chrisfore/anycubic_ha_local)
- [anycubic-kobra-x-lan](https://gitlab.com/grunna/anycubic-kobra-x-lan)
