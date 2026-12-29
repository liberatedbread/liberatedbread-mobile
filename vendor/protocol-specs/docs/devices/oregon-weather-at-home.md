# Oregon Scientific Weather@Home

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Oregon Scientific
> **Manufacturer Status**: Unsupported

## Overview

Desk weather stations with wireless outdoor sensors. Bluetooth gives indoor and outdoor
temperature and humidity, highs and lows, and hourly history.

| Model | Name in a scan |
|---|---|
| EMR211 | `IDTW211R` |
| RAR213HG | `IDTW213R` |
| BAR218HG | `IDTW218H` (its pressure reading is not decoded) |

The Anywhere Weather Kit is a different product.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

Connect and subscribe to every characteristic of the vendor service `74e7fe00`. The readings then arrive by themselves.

## Pairing

None found.

## Protocol Summary

Two 20-byte messages arrive on `74e78e10`. Temperatures are signed 16-bit, low byte first, in
tenths of a degree C.

| Message | Contents |
|---|---|
| Starts `01` | Temperature: indoor at byte 1, sensors 1 to 3 at 3, 5 and 7. Humidity: bytes 9 to 12 |
| Starts `82` | Highs and lows |

`ff 7f` as a temperature, or `7f` as a humidity, means there is no sensor.

`01 fb 00 22 01 ...` is 25.1 °C indoors and 29.0 °C outside.

Write `81 00 ff` to `74e78e03` for the indoor history, or `81 10 ff` for sensor 1. Hours come
back on `74e78e04`, five to a message. The standard battery characteristic gives the base's
battery.

See `device-specs/devices/oregon-weather-at-home.yaml` for the full spec.

## References

- [raspberry-pi-bluetooth-temperature](https://github.com/sighmon/raspberry-pi-bluetooth-temperature)
- [Oregon stations for Home Assistant](https://github.com/p7lejo/home-assistant-oregon-idtw211r)
- [BAR218HG manual](https://oregonscientific.com/global/manual/BAR218HG.pdf)
