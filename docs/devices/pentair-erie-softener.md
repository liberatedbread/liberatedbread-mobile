# Pentair / Erie connected water softener

> **Status**: Spec available (untested)
> **Protocol**: WiFi
> **Manufacturer**: Pentair (Erie Water Treatment)
> **Manufacturer Status**: Active

## Overview

A water softener with a Wi-Fi module. The app talks to it directly only during setup, over the softener's own network. Normal use goes through the cloud account. The setup step gives the softener the name of the server it reports to, so a home server may be possible. Nobody we know of has tried.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Setup over the softener network |
| Confidence | medium |

**Factory reset**: Not found in our sources.

## Pairing

No login is used in setup mode.

## Protocol Summary

The setup calls use plain HTTP. The address is in the spec.

The full machine-readable spec is `device-specs/devices/pentair-erie-softener.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The four setup calls and their field names, read from the app.

**Maybes**:

- That the softener can be pointed at a home server.

**Not known**:

- What the softener sends to its server.
- The units of interval and flow_interval. They are probably seconds.
- Whether any local service runs after setup.

## References

- [erie-connect](https://github.com/tgebarowski/erie-connect)
- [ha-erie-watertreatment](https://github.com/sebastienfr/ha-erie-watertreatment)
- [vanmarcke-softener](https://github.com/lemick007/vanmarcke-softener)
