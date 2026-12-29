# RADEX RD1212-BT Geiger Counter

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Quarta-Rad
> **Manufacturer Status**: Active

## Overview

A pocket Geiger counter. A client can ask for the dose rate.

**Do not rely on this for safety.** Only one byte of the answer is understood, and it stops at
2.55 µSv/h. A higher dose rate may read low.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low (from a small open-source program, not tried) |

Open the menu on the instrument and select Bluetooth. What it advertises is not known.

## Pairing

None found.

## Protocol Summary

Service `0bd51666-e7cb-469b-8e4d-2742f1ba77cc`, characteristic
`e7add780-b042-4876-aae1-112855353cc1`. Turn on indications, then write
`12 12 01 02` and ten zero bytes. The last byte of the answer, divided by 100, is the dose rate in
µSv/h. 0 means no reading yet. Ask at most every 30 seconds.

See `device-specs/devices/radex-rd1212-bt.yaml` for the full spec.
