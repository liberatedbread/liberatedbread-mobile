# Airzone Air Conditioning (Local API)

> **Status**: Spec Available (untested)
> **Protocol**: WiFi or Ethernet (HTTP)
> **Manufacturer**: Airzone
> **Manufacturer Status**: Active. Remote control through its cloud became a paid plan in 2026

## Overview

Airzone splits a ducted air conditioner into rooms. Its web server has a Local API that
the maker documents, and that needs no account, no password and no paid plan.

The facts come from Airzone's integration manual and from
[aioairzone](https://github.com/Noltari/aioairzone), the library behind Home Assistant's
integration. This project has not tried them on a system.

Machine-readable spec: `device-specs/devices/airzone-local-api.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, by the installer or the Airzone Cloud app |
| Method | `device_ui` |
| Found by | A network card that starts with `E8:4F:25`, then `POST /api/v1/webserver` |
| Passphrase protection | unknown |
| Confidence | low (the way onto the network is not covered) |

## Pairing

None. Anyone on the network can read and control it.

## HTTP Endpoints

Port 3000. `POST` reads and `PUT` changes.

| Method | Path | Description |
|--------|------|-------------|
| POST | `/api/v1/hvac` | Zones. `{"systemID": 0, "zoneID": 0}` gives all of them |
| PUT | `/api/v1/hvac` | Change a zone |
| POST | `/api/v1/webserver` | MAC address, firmware and Wi-Fi quality |
| POST | `/api/v1/version` | Version of the Local API |

| Field | Values |
|-------|--------|
| `on` | 0 or 1 |
| `setpoint` | Between the zone's `minTemp` and `maxTemp` |
| `mode` | 1 stop, 2 cooling, 3 heating, 4 fan, 5 dry, 6 auxiliary heating, 7 auto |
| `speed` | 0 auto, 1 to 3, up to 7 on some units |
| `units` | 0 Celsius, 1 Fahrenheit |

The mode belongs to the whole system. Send it to the zone that has a `modes` field, and
only send a number from that list. Airzone's manual leaves out 6; aioairzone has it.

!!! note "If requests fail for no reason"
    Many of these web servers fail when the headers and the body of a request arrive in
    separate network packets. Send both in one write.

## References

- [Airzone in Home Assistant](https://www.home-assistant.io/integrations/airzone/)
- [aioairzone](https://github.com/Noltari/aioairzone), with the maker's manual
