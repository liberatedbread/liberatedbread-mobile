# Atmotube PRO and PLUS

> **Status**: Spec Available (untested)
> **Protocol**: BLE (advertisement and GATT)
> **Manufacturer**: ATMO (Atmotube)
> **Manufacturer Status**: Active

## Overview

Portable air quality monitors. A scanner can read VOC, temperature, humidity, pressure and battery from the advertisement, and particles from the PRO's scan response. A connection gives the same values and the stored history.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Advertised name | `ATMOTUBE` |
| PRO / PLUS / 2.0 | Service UUID ends `8ab4` / `8ab3` / `8ab2` |
| Particle sensor | PRO only |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

1. Wake the monitor if it is off.
2. Scan actively and decode the manufacturer data. Expect: A 12-byte advertisement payload, and 9 more bytes in the scan response.
3. For live values, connect and subscribe to the four measurement characteristics.

**Factory reset**: No reset steps were found in the sources that were read.

## Pairing

Not needed for reads, as far as the vendor's page says. Close the Atmotube app first, because it may hold the connection.

## Protocol Summary

### Services

| UUID | Name | Properties |
|---|---|---|
| `db450002-8e9a-4818-add7-6ed94a328ab4` | VOC | read, notify |
| `db450003-…` | Humidity, temperature, pressure | read, notify |
| `db450004-…` | Status and battery | read, notify |
| `db450005-…` | PM1, PM2.5, PM10 | read, notify |
| `6e400001-…` | History (Nordic UART) | write, notify |

The advertisement is high byte first. GATT is low byte first.

### Advertisement

Company ID `ffff`, then 12 bytes. The vendor's example is `00d9f4982b1900018bc74135`: 217 ppb, 43 %, 25 °C, 1013.19 hPa, battery 53 %.

See `device-specs/devices/atmotube-pro.yaml` for every field.

## How sure are we?

Good for the PRO. The layouts are the vendor's, and its example decodes. The PLUS comes from the app only. The 1.0 and 2.0 facts are guesses and are marked so. Nothing was run on hardware.

Still unknown:

- PLUS scan response units.
- Atmotube 1.0 and 2.0 layouts.
- Reset steps, and how update mode is entered.

## References

- [Atmotube Bluetooth API](https://support.atmotube.com/en/articles/10364981-bluetooth-api)
- [atmotube-android-ble](https://github.com/atmotube/atmotube-android-ble)
- [ha-atmo](https://github.com/natekspencer/ha-atmo)
- [atmotuber](https://github.com/AtzeniMichele/atmotuber)
- [Atmotube PRO user manual v7](https://cdn.shopify.com/s/files/1/2156/7147/files/atmotube_pro_user_manual_v7_en.pdf?v=1668777246)
- [Atmotube PLUS user manual v6](https://cdn.shopify.com/s/files/1/2156/7147/files/atmotube_plus_user_manual_v6_en.pdf?v=1655981233)
