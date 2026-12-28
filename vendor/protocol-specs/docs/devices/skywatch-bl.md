# Skywatch BL Pocket Weather Stations

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: JDC Electronic SA
> **Manufacturer Status**: Active

## Overview

A pocket wind meter for a phone. Most of it uses standard Bluetooth services, so any app
that knows them can read it.

| Model | Measures |
|---|---|
| BL300 (yellow) | Wind speed, temperature, humidity |
| BL400 (green) | The same, and pressure |
| BL500 (blue) | The same, and UV index |

Wind direction on these models comes from the phone's compass, not from the sensor: face
the wind.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, but it pairs on first use |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app and guide, not tried) |

Press the button in the middle of the tube to switch it on, connect and accept the
pairing. No reset was found.

It can only be recognised for certain after connecting. While scanning it shows the
Environmental Sensing service, which many other sensors use too, and its factory name was
not found. The spec looks for names starting with `Skywatch`, which is a guess.

## Pairing

The app always pairs before it reads anything. No PIN was found.

## Protocol Summary

Numbers are low byte first.

| Characteristic | Value |
|---|---|
| `2a70` wind speed | Unsigned 16-bit, 0.01 m/s |
| `2a71` wind direction | Unsigned 16-bit, 0.01° (models with a compass) |
| `2a6e` temperature | Signed 16-bit, 0.01 °C |
| `2a6f` humidity | Unsigned 16-bit, 0.01 % |
| `2a6d` pressure | Unsigned 32-bit, 0.1 Pa |
| `2a7b` dew point, `2a79` wind chill | Signed byte, °C |
| `2a76` UV index | Unsigned byte |
| `2a19` battery | Percent |

The owner can correct the temperature, humidity, pressure and UV readings, and calibrate
the compass, through the vendor characteristic `495d0f12-5678-4fd8-a4af-ea77d7b06705`. A
request is an opcode, four zero bytes and the value: `06 00 00 00 00 9c ff` lowers the
temperature by 1 °C.

Factory calibration, test mode and firmware updates are left out.

See `device-specs/devices/skywatch-bl.yaml` for the full spec.

## References

- [Skywatch BL product page](https://www.jdc.ch/en/weather-station-for-smartphone/)
