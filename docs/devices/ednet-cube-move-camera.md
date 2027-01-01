# ednet cube move camera (87240)

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: ednet
> **Manufacturer Status**: Unsupported

## Overview

An indoor Wi-Fi camera that turns. Only its network traces are known. We have no stream address and no command.

## Hardware

| Property | Value |
|---|---|
| Radio | Wi-Fi 2.4 GHz |
| MAC prefix | 3c:49:37 |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `cloud_account` |
| Passphrase protection | unknown |
| Confidence | low |

The guide also describes adding the camera in the "LAN" part of the app.

1. Find the camera ID and the access password on the card in the box.
2. Add the camera in the app with both.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

The camera uses an ID and an access password from a card in the box.

## Protocol Summary

See `device-specs/devices/ednet-cube-move-camera.yaml` for every field.

## How sure are we?

Well supported:

- The request for /update.sh. Recordings of two cameras show it.

Maybes:

- What the camera does with an answer. We do not know if it is a risk.
- The MAC prefix as a way to recognise it.

Still unknown:

- The protocol between app and camera.
- Any local video address.

## References

No public page about this protocol was found in the research.
