# Lunii FLAM

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi
> **Manufacturer**: Lunii
> **Manufacturer Status**: Active

## Overview

An audio player for children with its own Wi-Fi. During setup the app joins the player's network and talks to it over a WebSocket. Version 3 of the Lunii storyteller also has Wi-Fi and uses the same app. Older storytellers are only a USB drive.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium (not tried by this project) |

The app joins the player's own network and opens a WebSocket at the player. Port and path were not found. The player's probable address is in the spec.

1. Use the Lunii app to add Wi-Fi.

## Pairing

None.

## Protocol Summary

The facts we have are under `protocol_details` in the spec.

## How sure are we?

Not very. Only the message kinds come from the app.

Not known yet:

- Network name, port and path.
- The JSON fields.
- Whether it answers on the home network.

See `device-specs/devices/lunii-flam.yaml` for the full spec.
