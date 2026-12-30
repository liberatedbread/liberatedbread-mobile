# ActronConnect Module

> **Status**: Spec Available (readings; untested)
> **Protocol**: WiFi (HTTP, read-only)
> **Manufacturer**: Actron Air
> **Manufacturer Status**: Active; the app is gone

## Overview

The Wi-Fi module that Actron sold before its Que and Neo controllers, for Classic, ESP
Plus, ESP Ultima, Platinum Plus and Platinum Ultima air conditioners. It serves two JSON
files on the home network. They show everything the wall controller shows, but can't
change anything: changes went through Actron's cloud.

The facts come from an open
[Home Assistant integration](https://github.com/fruffin/home-assistant-actron-connect).
This project has not tried them on a module.

Machine-readable spec: `device-specs/devices/actronconnect-module.yaml`. Where this page
and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, for a module that is already on the network |
| Method | `none`. How to join a network without the app is not known |
| Passphrase protection | unknown |
| Confidence | low |

Nobody has written down how the module joins a network without its app. When you change
your router, keep the old network's name and password, so that the module finds it again.
Don't reset a module that still works.

## Pairing

None. Anyone on the network can read the files.

## HTTP Endpoints

| Method | Path | Description |
|--------|------|-------------|
| GET | `/1.json` | `MacAddress`, `BlockID` and `firmwareVersion` |
| GET | `/6.json` | State, temperatures and zones |

| Field in `/6.json` | Meaning |
|--------------------|---------|
| `isOn` | On or off |
| `mode` | 0 auto, 1 heat, 2 cool, 3 fan only |
| `fanSpeed` | 0 low, 1 medium, 2 high |
| `setPoint`, `roomTemp_oC` | Target and room, °C |
| `compressorActivity` | 0 heating, 1 cooling, 2 idle |
| `enabledZones` | 1 or 0 for each zone |
| `individualZoneTemperatures_oC` | °C for each zone, where it is measured |

```bash
curl http://<module>/6.json
```

## What is missing

A way to change anything. The cloud passed changes on to the module, so what that
connection looks like is the next thing to find out: note which name the module asks the
DNS server for, and the port it connects to.

## References

- [Home Assistant integration](https://github.com/fruffin/home-assistant-actron-connect)
- [An owner's report that the app is gone](https://www.reddit.com/r/selfhosted/comments/18h2hcv/actron_connect_app_discontinued_rant/)
