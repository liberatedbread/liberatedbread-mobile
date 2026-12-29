# clim8 Power8 Heated Clothing

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: clim8
> **Manufacturer Status**: Active

## Overview

The second generation of clim8 heating, sold inside other brands' clothing. It regulates the heat
by itself. The wearer picks eco, comfort, boost or standby.

Clothing that shows up as Clim8 or Glove8 is [the first generation](clim8-core8-glove8.md).

**This heats clothing worn against the body and can burn skin.** Start low, keep Off within one tap,
and do not use it on anyone who cannot feel or react to heat.

What the heater does when the connection is lost is not known, so send Off before disconnecting.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `Power8` or `core8+` |
| Confidence | medium (from the vendor's app, not tried) |

Connect the battery. Gloves need one each and are two devices.

## Pairing

None found. The clothing stores an owner number, but whether it checks it is not known.

## Protocol Summary

Service `835e1400-a4ac-4365-b673-7df67396e9d8`. Numbers are low byte first.

| Characteristic | Use |
|---|---|
| `835e1401` | Temperature, signed, sixteenths of a degree Celsius |
| `835e1402` | Voltage in mV, current in mA, then on/off, battery and heater bits |
| `835e1405` | Write `f2` to sleep, `f3` to wake |
| `835e140c` | Selected mode and the settings of every mode |
| `835e140e` | Heat timer |
| `835e1410` | Humidity percent |

To change the mode, read `835e140c`, change only the low three bits of the first byte, and write
everything back. 1 is comfort and 3 is standby. Whether 0 is eco or boost depends on the product.

See `device-specs/devices/clim8-power8.yaml` for the full spec.

## References

- [clim8 for Android](https://play.google.com/store/apps/details?id=com.myclim8.clim8)
