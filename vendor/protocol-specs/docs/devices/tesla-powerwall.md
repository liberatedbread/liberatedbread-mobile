# Tesla Powerwall

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Tesla
> **Manufacturer Status**: Active

## Overview

The gateway of a Powerwall has a web page on the home network. This page tells how to
reach it. On a Powerwall 2 and Powerwall+ the page also has local addresses for power, charge and
the grid. They need a login. The spec lists them.

Machine-readable spec: `device-specs/devices/tesla-powerwall.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Passphrase protection | unknown |
| Confidence | medium |

!!! warning
    High voltage inside. Opening the panels is for an installer.

1. Join the Wi-Fi TEG- and three digits.
2. Open http://TEG- and the same digits in a browser, and accept the certificate
   warning.
3. Choose the home network on the page.

## How sure are we?

- **Well supported:** the Wi-Fi name, the web page and where the password is. Tesla's manuals say so.
- **Well supported:** the addresses and the login. They come from an open library that many owners use.
- **Maybe:** whether the newest firmware still has them.
- **Different:** the Powerwall 3. Its Wi-Fi details are on a QR label, and nothing local is known here.

## References

- [tesla_powerwall](https://github.com/jrester/tesla_powerwall): Open Python library for the
  local addresses.
- [Powerwall 3 setup
  guide](https://web.archive.org/web/20250613104955/https://energylibrary.tesla.com/docs/Public/EnergyStorage/Powerwall/3/DeviceSetupGuide/en-us/index.html):
  Archived installer guide for the Powerwall 3.
