# Kano Motion Sensor Kit

> **Status**: Spec Available (untested)
> **Protocol**: BLE GATT
> **Manufacturer**: Kano Computing
> **Manufacturer Status**: Abandoned

## Overview

The sensor board in Kano's **Star Wars The Force** and **Disney Frozen 2** coding kits. Four infrared sensors tell how near a hand is, and a ring of lights can be set. Kano went into administration in 2023. The board needs no account.

The machine-readable spec is `device-specs/devices/kano-4sb.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Name | Starts with `Kano-4SB` |
| FCC ID | 2ATYD-1009 |
| Power | 2 x AAA |
| Radio | Bluetooth LE 5.0 |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. Press the power button. The side light flashes.
2. Connect. No pairing is needed.
3. Subscribe to `11a70201-f691-4b93-a6f4-0968f5b648f8`.
4. Write `01` to `11a70302-f691-4b93-a6f4-0968f5b648f8` every 20 seconds.

**Factory reset:** None is described, and none appears to be needed.

**Rebinding:** Connect again.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | none |
| Confidence | medium |

The app connects without pairing or a password.

## Protocol Summary

All services use `11a7xxxx-f691-4b93-a6f4-0968f5b648f8`.

| Characteristic | Use |
|----------------|-----|
| `0201` | Four bytes: top, right, bottom, left. 255 is nothing near, lower is nearer |
| `0301` | Lights: mode byte, then RGB565 colours, high byte first |
| `0302` | Keep-alive |
| `0303` | Battery, 0 to 100 |
| `0304` | Brightness |
| `0101` to `0104` | Maker, software, hardware and board |

Red is `f8 00`, green `07 e0`, blue `00 1f`.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Services, sensor order, colour format and keep-alive, from the vendor app's code.

**Maybe**

- What light modes 0 and 2 do on the kit.
- The brightness range.
- That the battery value is a percentage.

**Not known**

- Order and number of the lights on each kit.
- Brightness range.
- Meaning of light modes 0 and 2 on the kit itself.
- The company number in the manufacturer data.
- Distance in cm for a sensor value.

## References

- [Kano The Force kit manual (FCC 2ATYD-1009)](https://fccid.io/2ATYD-1009/User-Manual/Uer-Mannul-4407693.pdf)
- [FCC test report 2ATYD-1009](https://fccid.io/2ATYD-1009/Test-Report/Test-Report-4407692.pdf)
