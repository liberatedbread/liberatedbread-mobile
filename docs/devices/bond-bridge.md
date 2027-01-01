# Bond Bridge and Smart by Bond devices

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Olibra
> **Manufacturer Status**: Active

## Overview

A hub that controls ceiling fans, shades and fireplaces by radio. Fans and lights sold as Smart by Bond have the same interface built in. It has a documented local HTTP API, a push feed over UDP, and a Bluetooth service used for setup.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | high |

1. Put the Bond on Wi-Fi with the Bond Home app.
2. Turn the Bond off and on. The token can be read for 10 minutes.
3. GET /v2/token and keep the token.
4. Send the token in the BOND-Token header on every other request.

Put the Bond on Wi-Fi with the vendor app first. After that no cloud is needed.

## Pairing

A client needs the token. Turn the Bond off and on, then read the token within 10 minutes.

## Protocol Summary

Plain HTTP with JSON. Every request except `/v2/sys/version` and `/v2/token` needs the `BOND-Token` header.

| Call | Use |
|---|---|
| `GET /v2/sys/version` | Model and firmware. No token needed |
| `GET /v2/token` | The token, when unlocked |
| `GET /v2/devices` | Device IDs |
| `GET /v2/devices/{id}/state` | Last known state |
| `PUT /v2/devices/{id}/actions/{action}` | Do something, body `{"argument": n}` or `{}` |

**Push feed.** Send one newline byte to UDP 30007. The Bond answers with its ID and then sends
changes. Repeat every 60 seconds. It stops after 125 seconds of silence. A broadcast of the same
byte finds every Bond on the network.

**Bluetooth.** Service `0000fd20-…` carries JSON lines with the same topics and methods. The
advertisement holds the Bond ID, model and firmware.

## How sure are we?

- **From the vendor's documents:** HTTP, mDNS and the push feed.
- **From the app only:** everything about Bluetooth. Nothing was seen on the air.
- Bond remembers what it sent. It cannot see what a fan really did.

See `device-specs/devices/bond-bridge.yaml` for the full spec.
