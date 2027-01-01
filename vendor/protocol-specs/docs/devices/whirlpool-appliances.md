# Whirlpool connected appliances

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi and BLE, set-up only
> **Manufacturer**: Whirlpool
> **Manufacturer Status**: Active

## Overview

Large appliances that need the vendor's cloud after set-up. Joining them to Wi-Fi works without the app.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium (not tried here) |

Older models: join the hotspot `WP_…` with the SAID code as the password and open the page named in the spec. Newer ones use Bluetooth.

## Pairing

For Bluetooth set-up, check that the phone and the appliance show the same 6 digits.

## Protocol Summary

Bluetooth set-up in service `00006678-9b4a-11e8-bfe4-dc4a3e13c140`: write the network name to
`6682`, the password to `6683`, the security type to `6684` (`3` is WPA2), then `1` to `6685`.
The appliance advertises a name that starts with `WP`. It reports progress on `6680` and errors on `6681`.

## How sure are we?

- **Good:** The services and the writing order, from the app.
- **Good:** The hotspot and its web page, from the app's help text.
- **Maybe:** The kinds of appliance in the advertisement come from short names in the app.
- **Maybe:** An access step may be needed before the Wi-Fi details are accepted.
- **Not known:** What the credentials characteristic wants.
- **Not known:** Whether anything works locally after set-up.

See `device-specs/devices/whirlpool-appliances.yaml` for the full spec.
