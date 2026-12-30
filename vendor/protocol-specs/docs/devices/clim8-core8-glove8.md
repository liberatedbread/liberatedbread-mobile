# clim8 Clim8 and Glove8 Heated Clothing

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: clim8
> **Manufacturer Status**: Active

## Overview

The first generation of clim8 heating, sold inside other brands' clothing. It regulates the heat
by itself. A client can read it and put gloves to sleep; the app has no heat level for this
generation. To switch a base layer off, disconnect its battery.

Clothing that shows up as Power8 or core8+ is [the second generation](clim8-power8.md).

**This heats clothing worn against the body and can burn skin.** Start low, keep Off within one tap,
and do not use it on anyone who cannot feel or react to heat.

What the heater does when the connection is lost is not known, so send Off before disconnecting.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `Clim8` or `Glove8` |
| Confidence | medium (from the vendor's app, not tried) |

Connect the battery. Each glove is its own device.

## Pairing

None found. The clothing stores an owner number, but whether it checks it is not known.

## Protocol Summary

Nordic UART service. Write to `6e400002…`, listen on `6e400003…`. `d0 4f 00` puts a glove to sleep.

Messages start with two bytes that name them. `b8 4d` is the short status, low byte first:

| Product | Fields after `b8 4d` |
|---|---|
| Clim8 | Two temperatures (two bytes each), heat, battery |
| Glove8 | One temperature, heat, battery |

Temperatures are signed, in sixteenths of a degree Celsius. Status and battery are also in the
advertisement.

See `device-specs/devices/clim8-core8-glove8.yaml` for the full spec.

## References

- [clim8 for Android](https://play.google.com/store/apps/details?id=com.myclim8.clim8)
