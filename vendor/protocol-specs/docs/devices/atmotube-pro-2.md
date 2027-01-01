# Atmotube PRO 2

> **Status**: Spec Available (untested)
> **Protocol**: BLE (GATT, MCUmgr for history)
> **Manufacturer**: ATMO (Atmotube)
> **Manufacturer Status**: Active

## Overview

A portable monitor with VOC, NOx, CO2, particles, temperature, humidity, pressure and GPS. It is not compatible with the older Atmotube PRO.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Advertised name | `ATMO` and four hex digits |
| Service | `bda3c091-e5e0-4dac-8170-7fcef187a1d0` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

1. Turn on the monitor. For a first connection, put it in bonding mode: the light blinks blue.
2. Scan for the service, connect and subscribe. Expect: measurement notifications.

**Factory reset**: No reset procedure was found. The shell has commands that clear the history and the bonds.

## Pairing

The monitor has a bonding mode, shown by a blue blinking light. Which reads need a bond is not stated.

## Protocol Summary

| UUID | Name | Properties |
|---|---|---|
| `bda3c092-…` | Air, battery and status (18 bytes) | read, notify |
| `bda3c093-…` | Particles (16 bytes) | read, notify |
| `bda3c094-…` | Position (18 or 19 bytes) | read, notify |
| `bda3c095-…` | Time of the newest stored record | read, notify |
| `8d53dc1d-…` | Shell, history files and firmware | write, notify |

Numbers are low byte first. `ffff` means no value and `fffe` means warming up. Test for them before scaling. The vendor's document is for firmware 3.1.0 and later.

!!! note "Particle values changed in firmware 3.0.17"
    Before it, divide by 10. From it, bit 15 clear means divide by 10, and bit 15 set means the low 15 bits are whole µg/m³. Read the firmware version first.

The position is private. Do not read it unless you need it.

See `device-specs/devices/atmotube-pro-2.yaml` for every field.

## How sure are we?

Good for the live values. The vendor's document and samples agree on them. Three things are disputed: status bits 1 and 2, the scale of the position error, and the length of the position. The scan response is a guess. Nothing was run on hardware.

Still unknown:

- Scan response byte order and company ID.
- Meaning of status bits 1 and 2.
- Which firmware adds the nineteenth position byte.

## References

- [Atmotube PRO 2 API documentation](https://support.atmotube.com/en/articles/12714501-atmotube-pro-2-api-documentation)
- [Atmotube PRO 2 API specification v1.5](https://cdn.shopify.com/s/files/1/2156/7147/files/Atmotube_PRO_2_-_API_specification_-_v.1.5.pdf?v=1778851938)
- [atmotube-pro2-python](https://github.com/atmotube/atmotube-pro2-python)
- [atmotube-pro2-android](https://github.com/atmotube/atmotube-pro2-android)
- [LED colours](https://support.atmotube.com/en/articles/12622036-what-does-each-led-color-on-the-atmotube-pro-2-indicate)
