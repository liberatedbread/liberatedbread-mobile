# Nanit Baby Cameras

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi
> **Manufacturer**: Nanit
> **Manufacturer Status**: Active

## Overview

Baby monitors that stream through the Nanit cloud. The camera also listens on the home network, but it wants a token that only the cloud gives out.

!!! warning "Safety"
    This is not a safety monitor. Do not rely on it to notice that a baby is in trouble. A lost connection can look like a quiet room.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium (not tried by this project) |

the Nanit app puts the device on the network.

1. Add the device in the Nanit app.

## Pairing

None.

## Protocol Summary

`wss://<camera>:442` with `Authorization: token <token>`, then binary protobuf messages.

## How sure are we?

Fairly sure of the local socket, which open clients use. Nobody has shown that it works without the cloud account.

Not known yet:

- How long a local token lasts.
- Whether the camera answers locally when its cloud is gone.
- What the Bluetooth setup service carries.

See `device-specs/devices/nanit-camera.yaml` for the full spec.
