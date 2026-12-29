# Duravit SensoWash Starck f

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Duravit
> **Manufacturer Status**: Active

## Overview

A shower toilet with a dryer, heated seat and motorised lid. Bluetooth starts and stops them
and changes the settings. Other SensoWash lines are not covered.

> **Warning:** warm water, hot air, a heated seat and a moving lid. Start nothing unless you
> are the person sitting there, and keep it out of automations.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Once, at the toilet |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

What the toilet broadcasts is not recorded, so pick it from a scan list or enter its address.

1. Connect, subscribe to `00014444` and write four zero bytes to it.
2. Press the Bluetooth button on the toilet. It sends a four-byte key.
3. Store the key. On later connections write it instead of the zeros.
4. Subscribe to `00012222` for replies.

## Pairing

No Bluetooth pairing. The four-byte key does that job, so treat it as a password.

## Protocol Summary

Commands go to `00013333`: `55 05`, a length (data bytes + 3), the function, its data, and the
sum of everything after `55 05`.

| Frame | Does |
|---|---|
| `55 05 03 01 04` | Stop |
| `55 05 03 0c 0f` | Small flush |
| `55 05 03 0b 0e` | Full flush |

The settings, washes, dryer and lid are in the spec. Ask for the state about every 30 seconds.
Cleaning, draining and descaling are left out.

See `device-specs/devices/duravit-sensowash-starck-f.yaml` for the full spec.

## References

- [esphome-sensowash](https://github.com/darrenweake/esphome-sensowash)
