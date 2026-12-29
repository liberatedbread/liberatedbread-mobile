# Grundfos ALPHA3

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Grundfos
> **Manufacturer Status**: Active

## Overview

A heating circulation pump (Model B). This spec reads flow, head, power, speed, energy and
running time.

> **Caution:** it can also change the pump's mode, which is described but not offered. A
> stopped pump can leave a house cold.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, but it pairs once |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

Look for the name `Alpha3`. Start the connection, then press the pump's Bluetooth button within
a few seconds. Close Grundfos GO first: the pump takes one client at a time.

## Pairing

Required, without a PIN. The button press confirms it, and the pairing is remembered.

## Protocol Summary

Requests and replies share the characteristic `859cffd1-036e-432a-aa28-1a0085b87ba9`. Replies
come in pieces of up to 20 bytes: join them until there are byte 1 + 4 bytes.

| Request | Gives |
|---|---|
| `27 07 e7 f8 0a 03 5d 01 21 52 1f` | Flow and head |
| `27 07 e7 f8 0a 03 57 00 45 8a cd` | Voltage, current, power, speed |
| `27 07 e7 f8 0a 03 57 00 01 82 8d` | Energy |
| `27 07 e7 f8 0a 03 5d 00 01 45 4c` | Starts and running time |

The data starts at byte 13, high byte first. Flow is a float in cubic metres per second and
head a float in tenths of a millimetre; `7f ff ff ff` means not available. The last two bytes
are a CRC-16.

See `device-specs/devices/grundfos-alpha3.yaml` for the full spec.

## References

- [ESPHome component](https://esphome.io/components/sensor/alpha3/)
- [openHAB binding](https://www.openhab.org/addons/bindings/bluetooth.grundfosalpha/)
