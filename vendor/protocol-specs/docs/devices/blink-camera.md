# Blink cameras and Sync Modules

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi (setup only)
> **Manufacturer**: Blink (Amazon)
> **Manufacturer Status**: Active

## Overview

Cameras, doorbells and Sync Modules from Blink. Only the setup is local. Video, arming and alerts
go through the Blink cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Setup network | `BLINK-` and four characters |
| Unit address in setup | Fixed, see the spec |
| Account | Needed |
| Confidence | medium (not tried by this project) |

The unit opens its own Wi-Fi network. The app reads the list of networks from it and sends back
the chosen one with its password. The messages are scrambled with a key from the Blink cloud, so
the setup cannot be done without an account.

## Pairing

None. The key from the cloud does that job.

## Protocol Summary

| Step | Request |
|---|---|
| Firmware and scrambling | `GET /api/get_fw_version` |
| Hand over the key | `POST /api/set/key` |
| List networks | `GET /api/ssids` |
| Send the chosen network | `POST /api/set/ssid` |

A scrambled message is a 16-byte IV, the AES-128-CBC text and a 32-byte HMAC-SHA256. Both keys
come from the session key with HKDF.

The app also holds a Bluetooth setup path on service `9760face-a234-4686-9e00-fcbbee3373f7`,
shared with Ring. It is likely for Ring-made models.

See `device-specs/devices/blink-camera.yaml` for the full spec.

## How sure are we?

The requests and the scrambling were read from the app and not tried. Which models use the
Bluetooth path is a guess.

The setup interface accepts signed firmware at `/api/set/app_fw_update`. This is documented as
advanced: a bad or interrupted upload could break the unit, so keep a known-good signed image and a
recovery path ready. The upload body format was not recorded, and no image is published here.

## References

- [blinkpy](https://github.com/fronzbot/blinkpy)
- [Home Assistant Blink integration](https://www.home-assistant.io/integrations/blink/)
