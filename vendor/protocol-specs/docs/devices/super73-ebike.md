# Super73 connected e-bike (Comodule platform)

> **Status**: Research (identify-only, untested)
> **Protocol**: BLE (Comodule white-label platform)
> **Manufacturer**: Super73 (hardware); Comodule (connected platform)
> **Manufacturer Status**: Active

## Overview

Super73's connected bikes use Comodule's white-label platform (the app is
`com.comodule.super`). The app finds the bike by its manufacturer data and talks
to it through two Comodule services: numbered properties, and authentication.
The meaning of each property number comes from the Comodule cloud, so this spec
identifies the platform and its transport but does not specify control. The machine-readable spec is
[`super73-ebike.yaml`](https://github.com/…/device-specs/devices/super73-ebike.yaml).

A separate `com.super73` app (an unrelated uni-app clone, "S73 A-Series") is
**not** this device and is excluded.

## Protocol summary

- **Identity**: manufacturer data under company `0x020F`; the whole payload is
  the module's serial. Other brands with the same Comodule module match too.
- **Properties**: service `00001554-1212-efde-1523-785feabcd123`. A write to
  `0000155f-…` is a 2-byte property id and an 8-byte value.
- **Security**: service `00002554-1212-efde-1523-785feabcd123`. The app writes a
  SHA-1 hash to `00002557-…`; where its two inputs come from is not known.
- **Firmware**: the app bundles the standard Nordic Secure DFU updater. Images come from the Comodule cloud.
- **Cloud**: `api.comodule.com` / `analytics.comodule.com`. The Connect module's
  cellular side reports tracking independently of the phone.

## How sure are we?

- **Reported**: the scan filter, the Comodule service UUIDs, the shape of a
  property write, and the cloud endpoints, from the app.
- **Fuzzy / unknown**: the property ids and units, how authentication
  gets its inputs, class/ride-mode switching and lock/alarm on the wire, and
  whether the bike works with no account. On a US-market e-bike, class/mode
  switching is safety-relevant and would be advanced.

## References

- Comodule SDK (Android)
