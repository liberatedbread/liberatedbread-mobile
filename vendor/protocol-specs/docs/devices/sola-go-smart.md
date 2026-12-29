# SOLA GO! smart Digital Level

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: SOLA
> **Manufacturer Status**: Active

## Overview

A small digital spirit level. It streams its angle as text and takes commands for the unit,
hold, relative angle and beeper. The app treats the RED DIGITAL level the same way.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Hold the power button for 1 second, then connect.

## Pairing

None found.

## Protocol Summary

Names contain `SOLA_`. The service is `0783b03e-8535-b5a0-7140-a304d2495cb7`; listen on the
characteristic ending `5cb8` and write to the one ending `5cba`.

A reading starts with `*25;`, then the status, the angle and the relative angle, split by
semicolons. Angles are always in degrees. Commands are text with a line feed:

| Command | Does |
|---|---|
| `*set;u;1;` | Degrees; 2 mm/m, 3 percent, 4 and 5 in/ft |
| `*set;h;1;` | Hold; 0 releases |
| `*set;r;1;----;----;` | Measure from this angle; 0 from level |
| `*set;v;1;` | Beeper on; 0 off |

See `device-specs/devices/sola-go-smart.yaml` for the full spec.
