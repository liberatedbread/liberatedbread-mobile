# OM SYSTEM and Olympus Cameras (OM Image Share)

> **Status**: Spec Available (untested)
> **Protocol**: BLE, then Wi-Fi (HTTP)
> **Manufacturer**: OM Digital Solutions
> **Manufacturer Status**: Active

## Overview

Bluetooth wakes the camera and starts its Wi-Fi. The client joins the camera's network and
lists and downloads pictures over HTTP. Others have used it with the OM-1 and E-P7. The TG-7
uses the same app but is not confirmed. The spec is identify-only.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, but the client needs the camera's QR code |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

The QR code holds the Wi-Fi name and password, and the Bluetooth name and passcode. Treat it as
a password. No account is needed.

## Pairing

The client logs in with the passcode from the QR code.

## Protocol Summary

Service `adc505f9-4e58-4b71-b8ca-983bb8c73e4f`. A command is `01`, a sequence number, data length
+ 3, a family, `01`, a sub-command, the data, a checksum and `00`. The checksum is the low byte
of family + 1 + sub-command + data.

| Command | Bytes (sequence 1) |
|---|---|
| Wake | `01 01 04 0f 01 01 02 13 00` |
| Start Wi-Fi | `01 01 04 1d 01 01 02 21 00` |

Then, over HTTP at the camera's fixed address (in the spec):

| Request | Result |
|---|---|
| `/get_commandlist.cgi` | What the camera supports |
| `/switch_cammode.cgi?mode=play` | Playback mode, needed for listing |
| `/get_imglist.cgi?DIR=/DCIM` | Files and folders |

See `device-specs/devices/om-system-cameras.yaml` for the full spec.
