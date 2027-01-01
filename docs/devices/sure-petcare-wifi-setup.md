# Sure Petcare Wi-Fi feeder (Wi-Fi setup)

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi (HTTP)
> **Manufacturer**: Sure Petcare
> **Manufacturer Status**: Active

## Overview

The newer Sure Petcare product that joins Wi-Fi without the hub, probably a feeder. This spec covers only
its Wi-Fi setup. Feeding and history go through the maker's cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium (not tried by this project) |

The device joins the home network over its own setup network. To use it, it must still be added to an account in the vendor app.

## Pairing

A pairing code from the app links the device to an account.

## Protocol Summary

Plain HTTP on the setup network. The address is in the spec.

| Request | Use |
|---|---|
| `GET /product` | What it is |
| `GET /scan_for_wifi` | Networks |
| `POST /connect_to_wifi` | `ssid`, `password`, `pairing_code` |
| `GET /check` | Progress, also of a firmware update. Wait until it is 100 before you end setup |
| `GET /closeap` | End setup |

The password travels as plain text. The pairing code is 32 random hex digits. The setup
network probably has the password `SurePetcare`.

See `device-specs/devices/sure-petcare-wifi-setup.yaml` for the full spec.

## How sure are we?

The address, paths and fields are clear in the vendor's app. Which product uses them is a guess from the
text around them.

## References

- No public links.
