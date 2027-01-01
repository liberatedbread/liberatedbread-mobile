# Valetudo (rooted vacuum)

> **Status**: Spec Available (unverified) — open by design; the rescue path
> **Protocol**: WiFi
> **Manufacturer**: Sören Beye (Hypfer) + community (vacuum vendors: Roborock, Dreame, Midea, 3irobotix)
> **Manufacturer Status**: Active

## Overview

Cloud-replacement software that runs ON a rooted robot vacuum (made by Roborock, Dreame, Midea or 3irobotix, and sold under several brands; see the [supported list](https://valetudo.cloud/pages/general/supported-robots/)), intercepting the vendor firmware's cloud comms and exposing a fully local UI/REST/MQTT. The canonical way to de-cloud a working robot.

## Protocol Summary

On-robot HTTP REST base `/api/v2` (Swagger at `/swagger/`); `GET /api/v2/` lists the robot's capabilities; `PUT .../BasicControlCapability` {start|stop|pause|home}. MQTT (`<prefix>/<identifier>/<Capability>/<property>`, `/set` to write) with Homie and Home Assistant autodiscovery carries status, battery, dock and attachment state, presets, and segment, zone and go-to cleaning. Requires rooting.

**Before a WiFi reset:** holding Home and Spot Clean together resets WiFi on most Xiaomi-ecosystem robots, but on the Eureka E20 Plus and E20 Evo Plus it is a full factory reset that removes Valetudo (use Spot Clean alone), and on the Xiaomi P2148 holding both buttons past 5 s does the same.

See `device-specs/devices/valetudo.yaml` for the full machine-readable spec.

## References

- <https://valetudo.cloud/>
- <https://github.com/Hypfer/Valetudo>
- <https://builder.dontvacuum.me/>
