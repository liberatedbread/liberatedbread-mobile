# Tohnichi CEM3-G-BT Torque Wrench

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Tohnichi
> **Manufacturer Status**: Active

## Overview

A torque wrench that sends each tightening result: torque, angle, pass or fail, date and
time. The maker's manual prints the format.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the maker's manual, not tried) |

Set the data output on the wrench to `bLE`, then connect to `CEM3-G-BT_` … `_BLE`.

## Pairing

Some phones and computers ask for a PIN. It is 1234 on every wrench.

## Protocol Summary

Service `55df0001-a9b0-11e3-a5e2-000190f08f1e`. Each result is one line ending in CR LF:

```
RE,001,+100.0,nm   ,+090,deg,OO,123456A,18/12/31,12:59:59
```

That is the count, torque and unit, angle and unit, judgement, ID, date and time. In the
judgement, the first letter is for torque and the second for angle: O in range, L low, H high.

A client can also set the unit, the limits and the ID. Limits decide which joints pass, so
check them on the wrench afterwards.

See `device-specs/devices/tohnichi-cem3-g-bt.yaml` for the full spec.
