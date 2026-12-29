# Powerpal Energy Monitor

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Powerpal (Amber Electric)
> **Manufacturer Status**: Active

## Overview

A battery reader that sticks over the blinking light of an electricity meter and counts the
blinks. Once it has been set up in the vendor's app it can be read directly, without the app
or cloud. The protocol comes from
[powerpal_ble](https://github.com/WeekendWarrior1/powerpal_ble).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, once, in the vendor's app |
| Method | `ble_provisioning` (vendor's app), then a direct connection |
| Confidence | medium (from open-source clients, not tried) |

You need two numbers:

- the six-digit **pairing code**, from the info pack or the app
- the **pulses per kWh** printed on your electricity meter, often 1000

## Pairing

Pair, then write the pairing code to `59da0011` on every connection. Nothing else can be read
until then. Send the code as a four-byte number, low byte first: `123123` is `f3 e0 01 00`.

## Protocol Summary

Service `59daabcd-12f4-25a6-7d4f-55961dce4205`. The characteristics share its ending.

| Characteristic | Use |
|---|---|
| `59da0011` | Pairing code |
| `59da0001` | Measurements: Unix time (4 bytes), pulses (2 bytes), low byte first |
| `59da0013` | Minutes per measurement, 4 bytes |
| `59da0009`, `59da0010` | Cloud key and device ID. **Private**: they open your usage history |

Energy in kWh is pulses ÷ pulses per kWh. After a reconnect the Powerpal sends stored
measurements, so skip any time you have already counted.

Leave the clock and light sensitivity as the app set them.

See `device-specs/devices/powerpal.yaml` for the full spec.
