# Yoto players

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (HTTP, set-up only)
> **Manufacturer**: Yoto
> **Manufacturer Status**: Active

## Overview

Audio players for children. Only the Wi-Fi set-up is local. Play control runs through Yoto's servers.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium (not tried here) |

Newer players open a network named `Yoto_` and three characters. Older players answer at another fixed address, given in the spec.

## Pairing

Newer players want the code that is printed or shown on the player.

## Protocol Summary

Older players take plain JSON: `GET /wifi/ssids`, then `POST /wifi/connect`.

Newer players use Espressif's set-up protocol over HTTP, with security 1.

## How sure are we?

- **Good:** The older set-up requests and the use of Espressif's protocol. The app shows both.
- **Maybe:** Which player uses which way is not known.
- **Maybe:** A missing local play control means only that none was found in the app.
- **Not known:** Which model uses which set-up.
- **Not known:** Whether a player answers any other request on the home network.
- **Not known:** How to start set-up mode on each model.
- **Not known:** Factory reset.

See `device-specs/devices/yoto-players.yaml` for the full spec.
