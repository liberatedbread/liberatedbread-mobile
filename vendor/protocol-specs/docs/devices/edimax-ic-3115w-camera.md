# Edimax IC-3115W camera

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Edimax
> **Manufacturer Status**: Active

## Overview

A small indoor Wi-Fi camera with its own web page. You can find it on the network and log in. We do not know the address of the video stream.

## Hardware

| Property | Value |
|---|---|
| Radio | Wi-Fi 2.4 GHz and Ethernet |
| Factory address | in the spec, as setup_endpoint |
| MAC prefix | 74:da:38 (all Edimax products) |
| Port | 80 |
| mDNS type | `_http._tcp.local.`, with the text `IC-3115W Network Camera` in the TXT record |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `wired` |
| Passphrase protection | plaintext |
| Confidence | medium |

The factory address is the fixed address in the spec when no router gives one.

**With a cable**

1. Connect the camera to the router with a cable.
2. Find it with the vendor tool, or open the fixed address in the spec from a computer on the same address range.
3. Log in with the password 1234, and change it.

**WPS**

1. Press the WPS / Reset button for 2 seconds. Expect: The light starts to flash.
2. Press the WPS button on the router within 120 seconds.

**Factory reset**: Clears all settings, with the password.

1. Hold the WPS / Reset button for more than 10 seconds.

**New phone or network**: Change the Wi-Fi settings on the camera page.

## Pairing

No pairing. The camera page asks for the user admin and the camera password.

## Protocol Summary

| Method | Path | What it does |
|---|---|---|
| GET | `/` | Live picture and settings, behind the camera password. |
| GET | `/IPCamDesc.xml` | Seen as the location in the UPnP announcements. Its content was not recorded. |

See `device-specs/devices/edimax-ic-3115w-camera.yaml` for every field.

## How sure are we?

Well supported:

- How it announces itself on the network. Two cameras were recorded.
- The setup, reset and default password. They are in the manual.

Maybes:

- If other Edimax cameras announce themselves the same way.

Still unknown:

- The video stream address. The manual names MJPEG and MPEG4, but no address.
- The commands behind the camera page.

## References

No public page about this protocol was found in the research.
