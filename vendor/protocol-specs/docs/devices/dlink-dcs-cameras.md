# D-Link DCS-930L and DCS-935L cameras

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: D-Link
> **Manufacturer Status**: Unsupported

## Overview

Two small indoor Wi-Fi cameras. They announce themselves in several ways, so a network scan can find them.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `device_ui` |
| Confidence | medium |

1. Put the camera on the network with the vendor's wizard.
2. Listen for its announcements.

Set the camera up with the vendor's wizard. The manual gives a fixed address for when no router answers: see `ap_ip` in the spec.

## Pairing

The web pages ask for the admin password the owner set. The manual gives the first sign-in as admin with no password.

## Protocol Summary

| Camera | Announcement |
|---|---|
| DCS-935L | mDNS `_dhnap._tcp` and `_http._tcp`, host `DCS-935L-<id>.local` |
| DCS-935L | SSDP, server `Linux, UPnP/1.0 DCS-935L/1.0`, location `https://<address>/HNAP1/` |
| DCS-930L (B1) | mDNS `_http._tcp`, name `DCS-930LB_<id>` |
| DCS-930L (B1) | SSDP, server `Cellvision UPnP/1.0`, a page named `rootdesc.xml` on a changing port |

The DCS-935L answers D-Link's HNAP protocol at `/HNAP1/`, on port 80 as well as over HTTPS. The
spec describes the sign-in. The DCS-930L also sends a broadcast to
UDP 12345 when it starts.

## How sure are we?

- **Seen in public recordings:** the announcements.
- **Checked against the recordings:** the HNAP sign-in. Five recorded sign-ins and fifteen signed
  requests give the same result when worked out again.
- **Not recorded:** how to get a picture.
- The manuals with the research also cover the DCS-932L. No recording of it exists here.

See `device-specs/devices/dlink-dcs-cameras.yaml` for the full spec.
