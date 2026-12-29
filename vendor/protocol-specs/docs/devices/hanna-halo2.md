# Hanna HALO2 pH Tester

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Hanna Instruments
> **Manufacturer Status**: Active

## Overview

A pocket pH tester (HI9810422). It streams pH, millivolts and temperature as lines of text.
The first HALO probes work differently and are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

With the Setup button in the battery compartment, choose `On BLU`, or `PAIr BLU` to use a PIN.
The tester can be found for up to 45 seconds.

## Pairing

Only if the tester is set to `PAIr BLU`: type the six digits it shows. `dEL PAIR` clears it.

## Protocol Summary

The tester sends manufacturer data `8f 07 01 00`. It uses the Nordic serial service. Write
`set meas on` to `6e400002` to start and `set meas off` to stop; there is no line ending.

Each line is split by commas:

| Field | Value |
|---|---|
| 0 | `M` for a reading |
| 1 | `-`, `T` tagged, `W` settling, `S` settled |
| 2 | Status bits, as a decimal number |
| 3 | pH |
| 5 | mV |
| 7, 8 | Temperature and its unit |

`info` and `get battery` also work.

See `device-specs/devices/hanna-halo2.yaml` for the full spec.
