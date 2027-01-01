# Jooki children's music player

> **Status**: Spec Available (untested)
> **Protocol**: MQTT over WebSocket, HTTP
> **Manufacturer**: MuuseLabs
> **Manufacturer Status**: Unsupported

## Overview

A music player for children. Figures start playlists. It has its own MQTT server, so home automation can drive it
without the cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | low |

**Factory reset**: in the app's settings, or `GET /cmd/factory_reset` on port 80. It erases the music too. No button
reset is recorded.

## Pairing

Pairing required: Unknown. Security mode: `none`. The app connects without a name or password.

## Protocol Summary

### Talking to it

Open MQTT over WebSocket at port 8000, subscribe to `/j/web/output/state` and publish `{}` to
`/j/web/input/GET_STATE`. Publish `{}` to `/j/web/input/DO_PAUSE` to pause.

Keep it on a network you trust. Anyone who can reach the player can control it, and an old update call lets them
do more than that.

See `device-specs/devices/jooki-speaker.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the port, the topics and the message names
- **Well supported**: the top-level parts of the state message
- **Maybe**: whether every firmware accepts a client without a login; the app sends none
- **Maybe**: the volume range, probably 0 to 100
- **Maybe**: the fields inside device, power and Wi-Fi state
- **Well supported**: the Bluetooth setup service, and the repeat and battery values
- **Unknown**: How to reset the player without the network.
- **Unknown**: Whether the first model has the Bluetooth setup service.
- **Not tested**: none of this was run on a device by this project.
