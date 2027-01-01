# Zooz Z-Box Hub

> **Status**: Spec Available (untested)
> **Protocol**: LAN (HTTP)
> **Manufacturer**: Zooz (built with Fibaro)
> **Manufacturer Status**: Active

## Overview

A Z-Wave hub with Fibaro's software and a local web interface.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium (not tried here) |

Join `ZB-` and four characters, open the hub page (address in the spec) and sign in with `admin` and `admin`. Then create your own local sign-in.
Later the hub answers at `http://zb-NNNNNNNN.local/`, where the N are its serial number.

If the hub loses its network, it opens the `ZB-` hotspot again. Join it and choose the new network under **Settings**, **Network**, **WiFi Connection**.

## Pairing

Basic sign-in with a local user.

## Protocol Summary

`GET /api/devices` with Basic sign-in lists all devices. `POST /api/devices/<number>/action/turnOn`
controls one. The hub shows its own full list: use the icon at the bottom left of the web page.

## How sure are we?

- **Good:** A local interface exists and is documented on the hub.
- **Good:** Set-up and reset steps come from the maker.
- **Good:** The maker's Z-Box app holds most of the same request paths.
- **Maybe:** How each request behaves comes from Fibaro hubs, not from a Z-Box.
- **Not known:** Which Fibaro requests the Z-Box leaves out or adds.

See `device-specs/devices/zooz-zbox-hub.yaml` for the full spec.
