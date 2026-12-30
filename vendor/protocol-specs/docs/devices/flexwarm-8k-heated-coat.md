# Flexwarm / 8K Heated Coat

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Flexwarm (8K)
> **Manufacturer Status**: Unsupported (shop closed, app withdrawn)

## Overview

A coat with heated zones for the back, gloves and chest, each with its own target temperature.
The maker's waist belt, bag, scarves and knee pads use the same service but are not covered.

**This heats clothing worn against the body and can burn skin.** Start low, keep Off within one tap,
and do not use it on anyone who cannot feel or react to heat.

What the heater does when the connection is lost is not known, so send Off before disconnecting.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `COAT-A3T1-01` or `COAT-A2T1-05` |
| Confidence | medium (from the vendor's app, not tried) |

In pairing mode the names are `A3T1-COAT-01` and `A2T1-COAT-05`. The app only adds a new coat
in that mode, and then writes `01` to `450e` to leave it. How to start pairing mode is not known.

## Pairing

None.

## Protocol Summary

Service `4500`. Temperatures are whole degrees Celsius, one byte each.

| Characteristic | Use |
|---|---|
| `4501` | Current temperature |
| `4502` | Targets: back, gloves, chest. 0 is off |
| `4503` | Battery percent |
| `4504` | The coat's own low, middle and high for each zone |
| `4509` | Outside temperature |
| `450a` | Zones that heat: 1 back, 2 gloves, 4 chest, added up |
| `450f` | Write `01` to stop the heat and switch off |

Read `4504` first and never go above the coat's own high temperature. The spec stops at 45 °C.

See `device-specs/devices/flexwarm-8k-heated-coat.yaml` for the full spec.
