# Teltonika EYE Sensor (BTSMP1)

> **Status**: Spec Available (untested)
> **Protocol**: BLE (broadcast)
> **Manufacturer**: Teltonika
> **Manufacturer Status**: Active

## Overview

A small sealed tag, made for vehicle trackers. It broadcasts temperature, humidity,
movement, tilt, a magnet switch and its battery, so any phone or computer in range can
read it without connecting. Teltonika publishes the layout.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's documentation, not tried) |

Some are shipped asleep. Hold any magnet against the sensor until its LED blinks.

Scan **actively**. As shipped, the readings are in the scan response, which a passive scan
does not ask for.

The PIN for changing settings is `123456` on every new sensor. Change it: anyone nearby can
otherwise change the settings or put the sensor to sleep.

## Pairing

None for reading.

## Protocol Summary

Manufacturer data, company ID `0x089A`. After the company ID come version `01`, a flags
byte, and then only the fields whose flag is set. Numbers are high byte first.

| Flag bit | Meaning | Bytes that follow |
|---|---|---|
| 0 | Temperature | 2, hundredths of a °C |
| 1 | Humidity | 1, % |
| 2, 3 | Has a magnet switch; magnet detected | none |
| 4 | Movement | 2: top bit moving, the rest a count |
| 5 | Tilt | 3: pitch (1), roll (2), signed degrees |
| 6 | Battery under 15% | none |
| 7 | Battery voltage | 1: raw × 10 + 2000 mV |

Example: `01 b7 08b4 12 0ccb 0bffc7 67` is 22.28 °C, 18%, not moving, 3275 movements, pitch
11°, roll −57°, 3030 mV.

How temperatures below zero are sent is not documented clearly, so check yours in a freezer
before relying on it.

See `device-specs/devices/teltonika-eye-sensor.yaml` for the full spec.
