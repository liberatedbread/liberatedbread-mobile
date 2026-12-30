# Heatlover Heated Clothing

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Heatlover (9286-7373 Quebec Inc.)
> **Manufacturer Status**: Active

## Overview

Heated clothing, such as a puffer vest, with up to three heaters. The controller advertises as `JD-V38`.

!!! warning "Heat against the body"
    Start low and choose the level with the wearer. Turn the heat off before disconnecting,
    and do not use it on anyone who cannot feel or react to heat.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Switch the garment on, connect and ask for the status.

## Pairing

The app has its own pairing exchange: start, wait for the garment to report 2, then confirm.
Whether the garment insists on it is not known.

## Protocol Summary

Service `0000ae30`. Write to `0000ae01`, listen on `0000ae02`.

`6a <checksum> 00 <command> <data> 97`

The checksum is the two's complement of the sum of everything between it and the final `97`.

| Frame | Meaning |
|---|---|
| `6a fe 00 02 97` | Off |
| `6a ff 00 01 97` | On |
| `6a ee 00 12 97` | Ask for status |
| `6a 65 00 20 03 28 28 28 97` | Hold 40 °C |

The temperature, 38–55 °C, is sent three times. The byte before it is 3 up to 44 °C, 4 up to
50 and 5 above that.

See `device-specs/devices/heatlover-heated-gear.yaml` for the full spec.
