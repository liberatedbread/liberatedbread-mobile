# ZWO Seestar smart telescopes

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (TCP JSON), BLE for set-up
> **Manufacturer**: ZWO
> **Manufacturer Status**: Active

## Overview

A telescope with a camera and a motor mount. It is controlled with JSON over TCP on the local network.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium (not tried here) |

Join its hotspot, such as `S50_xxxxxx`, `S30_xxxxxx` or `S30 Pro_xxxxxx`, password `12345678`. Or use the app to put it on your own Wi-Fi.

## Pairing

No pairing. Firmware 7.18 and later ignores clients that did not sign a challenge with the key from the vendor's app.

## Protocol Summary

Connect to TCP port 4700 and send one JSON message per line:

`{"id":1,"method":"get_device_state"}`

Send something at least every 15 seconds. Pictures come from port 4800 and live video from RTSP
port 4554. Firmware 7.18 and later needs a signature, 10.03 and later also encryption. Both are
described in the spec.

## How sure are we?

- **Good:** Ports and commands. An open client uses them.
- **Good:** The hotspot password and the reset, from the manual.
- **Not known:** The commands of ASIAIR controllers.

See `device-specs/devices/zwo-seestar.yaml` for the full spec.
