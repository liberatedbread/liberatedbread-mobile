# Huepar S60-BT Laser Distance Meters

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Huepar (Zhuhai Levelsure Technology Co., Ltd.)
> **Manufacturer Status**: Active

## Overview

A pocket laser distance meter that a phone can trigger, set up and read. The S60R-BT has a
red beam and the S60G-BT a green one.

Written from the Huepar app. The app sorts laser meters into families by name, and shows
the S60 as `LDM-S`. This has not been checked on a meter.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Turn the meter on, switch its Bluetooth on and connect. No account, PIN or reset was found.

## Pairing

None found.

## Protocol Summary

Service `fff0`: subscribe to `fff1`, write to `fff2`. Every message is `f1`, two command
bytes, data, and the low byte of the sum of everything after `f1`.

| Send | Bytes |
|---|---|
| Measure | `f1 04 01 01 06` |
| Start continuous | `f1 01 01 02 04` |
| Stop continuous | `f1 04 03 00 07` |
| Status (battery, unit, mode) | `f1 02 02 01 05` |
| Live angle on, off | `f1 02 03 01 06`, `f1 02 03 00 05` |

A reading starts `f1 04 01`. After a two-byte length come the display's unit, the mode and
a list of values, each with a tag byte. In `f1 04 01 00 07 01 01 31 30 00 30 39 d8`:

- `31` is a positive result (`1x` angle, `2x` distance, `3x` result);
- in `30 00 30 39` the first digit, 3, is the number of decimals and the rest is 12345,
  so the result is 12.345 m.

The spec's ready-made fields cover readings with one distance. An area or volume has several
values, with the result last, and needs the list to be read.

Values are in metres whatever the display shows. The larger `LDM-GQ` meters send a
different, 28-byte block, which is in the spec too.

See `device-specs/devices/huepar-s60-bt.yaml` for the full spec.

## References

- [Huepar app](https://huepar.com/pages/huepar-app)
- [ImageMeter: supported Bluetooth devices](https://www.imagemeter.com/manual/bluetooth/devices/)
