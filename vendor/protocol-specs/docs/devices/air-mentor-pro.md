# Air Mentor Pro

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: CoAsia
> **Manufacturer Status**: Unsupported

## Overview

An indoor air monitor (8096-AP) for CO2, PM2.5, PM10, volatile compounds, temperature and
humidity. It broadcasts every reading, so nothing needs to connect. The Air Mentor 2 and 2S
are different products.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

Switch it on and scan. Two broadcasts alternate; wait for both.

## Pairing

None.

## Protocol Summary

The readings are in the manufacturer data. The first two bytes, where a company number belongs,
are the frame type. Numbers are high byte first.

| Frame | Bytes | Value |
|---|---|---|
| `22 21` | 2-3 | Volatile compounds, unit not known |
| | 4-5 | Temperature in the case, hundredths of a degree C above -40 |
| | 6 | Correction to subtract, tenths of a degree |
| | 7 | Humidity in the case, percent |
| | 8-9 | Air quality index |
| `21 21` | 2-3 | CO2, ppm |
| | 4-5 | PM2.5, µg/m³ |
| | 6-7 | PM10, µg/m³ |

`22 21 00 b9 19 63 33 2d 01 45` is 24.99 °C in the case and 19.89 °C in the room. The room
humidity needs a correction too; the formula is in the spec.

After connecting, an owner saw the standard Device Information and Battery services and two
vendor services: `2dd62dfe-b55c-4d82-ac85-212f500b512e` and
`9e5d1e47-5c13-43a0-8635-82ad38a1386f`. The second one is a firmware
update service of Broadcom chips. What the first one does is not known.

See `device-specs/devices/air-mentor-pro.yaml` for the full spec.

## How sure are we?

The broadcast comes from one open client with worked examples. The list of services comes from
one forum post. This project has not tried a monitor.

## References

- [AirMentorPro2_SmartThings](https://github.com/philippeportesppo/AirMentorPro2_SmartThings)
- [User manual (FCC)](https://fccid.io/2AEGI-8096-AP/User-Manual/User-Manual-3110739)
