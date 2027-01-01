# Deeper castable sonar

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Deeper
> **Manufacturer Status**: Active

## Overview

A fish finder that floats on the water. It makes its own Wi-Fi network, and the phone joins it. First models used Bluetooth Classic.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `none` |
| Confidence | low |

1. Put the sonar in water. It turns on by itself.
2. Join its Wi-Fi network.
3. Open TCP <device> port 50007.

Join the sonar's Wi-Fi network.

## Pairing

No sign-in was seen, but the messages were not decoded.

## Protocol Summary

`<device>` is the fixed address listed in the spec under `fixed_addresses`.

| Link | Address |
|---|---|
| Sonar | `<device>`, TCP 50007 |
| Second device | `<second device>`, TCP 50010. Probably the range extender or the Quest boat |
| Readings | The phone listens on UDP 2000 |
| First models | Bluetooth serial port |

## How sure are we?

- **From the app:** addresses, ports and network names.
- **Guess:** what the second address is for.
- **Not known:** the content of the messages.

See `device-specs/devices/deeper-sonar.yaml` for the full spec.
