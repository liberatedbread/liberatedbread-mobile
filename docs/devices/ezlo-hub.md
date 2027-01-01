# Ezlo hubs

> **Status**: Identify-only (untested)
> **Protocol**: LAN (HTTPS)
> **Manufacturer**: Ezlo Innovation
> **Manufacturer Status**: Active

## Overview

Home automation hubs with an HTTPS interface on the local network.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium (not tried here) |

Add the hub in the vendor's app once. Then switch on access without a token on the vendor's API page.

## Pairing

A token from the vendor's cloud, unless you switch that off. Then anyone on the network can control the hub.

## Protocol Summary

The hub announces itself over mDNS as `_ezlo._tcp.local.`, with its serial number in the TXT
record `Serial`.

`https://<address>:17000/v1/method/hub/info/get`

`https://<address>:17000/v1/method/hub.item.value.set?_id=<item>&value_bool=true`

Use HTTP 1.1 and accept the self-signed certificate.

## How sure are we?

- **Good:** The port, the info, set and scene requests, and how to switch the token off. The maker describes them.
- **From the app:** The mDNS name and the Bluetooth set-up service.
- **Maybe:** The addresses for the two lists are a guess from the other ones.
- **Not known:** The Bluetooth set-up order.
- **Not known:** The advertised Bluetooth name.
- **Not known:** The addresses for the two list requests were not in the guide.

See `device-specs/devices/ezlo-hub.yaml` for the full spec.
