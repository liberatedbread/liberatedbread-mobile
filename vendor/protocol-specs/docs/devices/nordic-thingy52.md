# Nordic Thingy:52

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Nordic Semiconductor
> **Manufacturer Status**: Active

## Overview

A battery sensor kit (nRF6936, PCA20020): climate, air quality, colour, motion, a button, a
coloured light, a speaker and a microphone. Nordic publishes the protocol and firmware.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (Nordic's documentation, not tried) |

Switch it on and connect.

## Pairing

None. Anyone nearby can connect.

## Protocol Summary

UUIDs are `ef68XXXX-9b35-4933-9b10-52ffa9740042`. It advertises `0100`. Subscribe to a
characteristic to get its readings. Numbers are low byte first.

| Characteristic | Data |
|---|---|
| `0201` temperature | Signed whole °C, then hundredths |
| `0202` pressure | Signed 32-bit hPa, then hundredths |
| `0203` humidity | % |
| `0204` air quality | Estimated CO2 ppm, volatile compounds ppb, 16 bits each |
| `0301` light | `00` off, `01 r g b` steady, `02` breathe, `03` one flash |
| `0302` button | 1 pressed, 0 released |
| `0406` raw motion | Acceleration / 1024 g, rotation / 32 °/s, compass / 16 µT |

Below 0 °C the firmware spoils the hundredths, so use only the whole degrees.

See `device-specs/devices/nordic-thingy52.yaml` for the full spec.
