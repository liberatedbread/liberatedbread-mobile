# Control4 controllers (Director)

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Snap One
> **Manufacturer Status**: Active

## Overview

The controller of a Control4 home. It runs lights, music and locks, and has a local web API. The key for that API comes from the owner's Control4 account.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium |

1. Find the controller's address in the router.
2. Sign in to the Control4 account and get a key for this controller. pyControl4 shows how.
3. GET /api/v1/items with the key.

A dealer installs the system. The owner's account then gives a key for the controller.

## Pairing

A client needs a key from the owner's Control4 account. If the cloud closes, no new key can be had.

## Protocol Summary

HTTPS on port 443, with `Authorization: Bearer <key>`.

| Call | Use |
|---|---|
| `GET /api/v1/items` | Everything in the home |
| `GET /api/v1/items/{id}/variables` | Values of one item |
| `GET /api/v1/items/{id}/commands` | What the item can do |
| `POST /api/v1/items/{id}/commands` | Do it |

The POST body has `async`, `command` and `tParams`.

To find the controller, the app sends an SSDP-style `M-SEARCH` with `ST: c4:director` to
239.255.255.250 port 1900 and looks for a reply that has the controller's name in it.

## How sure are we?

- **From pyControl4 and the vendor app:** every call.
- **From the vendor app only:** the search. The fields of the reply are not known.
- **Fuzzy:** `POST /api/v1/localjwt` may give a key without the cloud, for a login of the controller itself.
- The key expires, so a client needs the account again from time to time.

See `device-specs/devices/control4-director.yaml` for the full spec.
