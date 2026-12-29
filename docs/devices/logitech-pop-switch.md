# Logitech POP Home Switch

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Logitech
> **Manufacturer Status**: Abandoned

## Overview

A battery button made for Logitech's hub and cloud. The button itself is Bluetooth and
broadcasts when pressed, so it works without either.

This is the smart home button, not the POP Keys keyboard or POP Mouse.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

Unplug the old hub, then press the button near the receiver. Look for a name starting with
`Logi Switch` and company number 257. The button is silent until pressed.

## Pairing

Not needed for presses. Telling single, double and long presses apart needs a connection and, by one report, pairing.

## Protocol Summary

Each press sends the same broadcast for two to five seconds. Byte 5 after the company number
changes with every press, and bytes 9 and 10 are the battery voltage, so:

- Ignore bytes 9 and 10. Any other change is a new press.
- The same bytes after more than 2 seconds of silence are also a new press.
- A burst on the 7204.5 second beat after the last activity is a sign of life. Ignore it.

Over a connection, characteristic `fff4` sends `02` for a single press, `03` long and `04`
double. Connecting is slow and can make the receiver miss other buttons.

See `device-specs/devices/logitech-pop-switch.yaml` for the full spec.

## References

- [ha-logi-pop](https://github.com/andy911850/ha-logi-pop)
- [logi-pop-ha-bridge](https://github.com/amussey/logi-pop-ha-bridge)
- [Setup guide](https://www.logitech.com/assets/64671/19/pop-home-switch.pdf)
