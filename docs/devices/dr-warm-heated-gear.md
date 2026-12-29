# Dr.warm Heated Gear

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Dongguan S-King (Dr.warm)
> **Manufacturer Status**: Active

## Overview

Heated insoles, socks, shoes, caps, tops and trousers. Left and right are separate Bluetooth
devices, so send every command to both.

!!! warning "Heat against the body"
    Start low and choose the level with the wearer. Turn the heat off before disconnecting,
    and do not use it on anyone who cannot feel or react to heat.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Charge the gear fully, switch it on and connect. Names start with `Dr.warm`, such as
`Dr.warm Insole_L`.

## Pairing

None found.

## Protocol Summary

Service `0000fff0`. Write to `0000fff7`; reading it returns the current setting. The app sends
each command twice.

| Frame | Meaning |
|---|---|
| `18 48 00 e7` | Off |
| `18 41 <°C> e7` | On, at this temperature |

Insoles take 25–55 °C. The app offers up to 100 °C for other gear, but nothing shows whether
that is a real temperature, so the ordinary command in the spec stops at 55.

Status arrives on `0000fff6` as `af <mode> <level> <temperature>`. Battery is the standard
Battery Service.

See `device-specs/devices/dr-warm-heated-gear.yaml` for the full spec.
