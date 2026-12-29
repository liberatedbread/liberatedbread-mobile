# Testo Smart Probes (405i, 549i)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Testo
> **Manufacturer Status**: Active

## Overview

Probes for heating, cooling and ventilation work. The 405i measures air speed and temperature,
the 549i pressure. The other Smart Probes probably work the same way, but that is not shown.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from two open-source programs, not tried) |

Switch the probe on, close the Testo app and connect.

## Pairing

None found.

## Protocol Summary

A 405i is named `T405i SN:` and its serial number. Turn on notifications on `fff2`, then write
three messages to `fff1`, half a second apart:

```
56 00 03 00 00 00 0c 69 02 3e 81
20 00 00 00 00 00 07 7b
11 00 00 00 00 00 03 5a
```

Readings follow about once a second. Each has an 8-byte header, the length of the name, the name in
text (`Velocity`, `Temperature`, `BatteryLevel`, `DifferentialPressure`) and the value as a
float32, low byte first. A reading spans more than one notification.

See `device-specs/devices/testo-smart-probes.yaml` for the full spec.
