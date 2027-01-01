# SensorBlue ThermoBeacon Hygrometers

> **Status**: Identify only (untested; no measurement handler yet)
> **Protocol**: Passive BLE advertisements
> **Manufacturer**: SensorBlue / SEVEN-LIKE (OEM relationship unresolved)
> **Manufacturer Status**: Active

## Overview

SensorBlue WS03/WS07/WS08 and ThermoBeacon devices can provide live temperature,
humidity and battery voltage without a connection or cloud account. This is a
protocol reference, not a supported mobile integration yet. After manual candidate
selection, the passive parser requires ALL of advertised service UUID
`0000fff0-0000-1000-8000-00805f9b34fb`, one numeric manufacturer key (`0x10`,
`0x11`, `0x14`, `0x15`, `0x18`, `0x1b` or `0x30`) and a reconstructed 20- or
22-byte record.

Those numbers are **not** proven mappings to WS03, WS07 or WS08, nor unique
company identity. Do not infer a retail model from one. Automatic discovery is
disabled: `fff0` alone, a numeric manufacturer key alone and every other partial
combination must fail to select this spec. A 22-byte record corroborates identity
only; measurements require the 20-byte form.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No provisioning — power the sensor, select it manually, then verify the compound advertisement |
| Method | `ble_direct`, passive only |
| Passphrase protection | `not_applicable` |
| Confidence | Medium (public parser and fixtures; no new scan) |

**Factory reset**: Unknown. No reset was established. Passive monitoring holds no
host credential or network binding to clear.

**Rebinding**: Repeat manual selection and compound verification on the
replacement controller. No old phone, factory reset or credentials are needed.

## Pairing

No pairing or bonding is needed for the passive stream. Connected history and
settings are a different surface and are not implemented by this spec.

## 20-Byte Measurement Record

Prepend the scanner's numeric key as a little-endian uint16 to the manufacturer
payload. Decode measurements only when the result is exactly 20 bytes. A 22-byte
record identifies the family but produces no measurement here; other lengths are
rejected.

| Offset | Type | Meaning |
|--------|------|---------|
| 0 | uint8 | Numeric device ID; no retail-model mapping |
| 3, bit 7 | flag | Raw button event (library maps it to an occupancy-style event) |
| 10–11 | uint16 LE | Battery millivolts |
| 12–13 | int16 LE | Temperature in 1/16 °C, signed |
| 14–15 | uint16 LE | Humidity in 1/16 % RH |

Discard the whole measurement if temperature exceeds 100 °C or humidity exceeds
100 %. Battery percentage is a piecewise estimate, not a transmitted field; the
exact estimate rules are in the YAML and any UI must label the result estimated.
Millivolts are the authoritative battery value.

`tests/test_sensorblue_thermobeacon_spec.py` checks public sanitized and
synthetic boundary vectors, signed values, invalid ranges and both packet lengths.

## Out of Scope

The 22-byte record's additional semantics, connected history/settings/calibration,
all writes, TomatoClock and any guessed numeric-ID-to-retail-model mapping. No
standalone official WS03 or WS08 manual was verified; a SensorBlue WS07 user guide
was reviewed.

## References

- [Bluetooth-Devices/thermobeacon-ble](https://github.com/Bluetooth-Devices/thermobeacon-ble)
- [Home Assistant ThermoBeacon integration](https://www.home-assistant.io/integrations/thermobeacon/)
- [Sensor Blue on Google Play](https://play.google.com/store/apps/details?id=com.beyondtel.sensorblue)
