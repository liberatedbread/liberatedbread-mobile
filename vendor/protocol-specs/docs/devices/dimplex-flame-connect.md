# Dimplex Flame Connect electric fires

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Glen Dimplex
> **Manufacturer Status**: Active

## Overview

Electric fireplaces from Dimplex that use the Flame Connect app. They have a flame effect, lights, sound
and usually a fan heater. Older ones are controlled over Bluetooth. Newer ones are set up over
Bluetooth and then controlled through the maker's cloud.

Keep the front of the fire clear, and do not start the heat in an empty room.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_direct`, `ble_provisioning` |
| Confidence | medium (not tried by this project) |

Bond with the PIN of the fire, then read and write. A fire with Wi-Fi can also be given the home network over the same connection.

## Pairing

The app keeps a PIN per fire. The advertised name is the ID of the fire.

## Protocol Summary

Each setting is its own characteristic, `0000xxxx-0000-1000-8000-00805f9b34fb`.

| Number | Use | Format |
|---|---|---|
| `1001` | Heating mode | mode, timer mode, level, duration, whole degrees, 0 |
| `1023` | Target temperature | whole degrees, tenths: `15 05` is 21.5 |
| `1005` | Unit | 0 Celsius, 1 Fahrenheit |
| `1017` | Countdown | on/off, step of 30 minutes |
| `1027` | Minutes left | 16 bits, low byte first |
| `4008` | Flame effect | 0 or 1 |
| `4009` | Height | 1 to 6 |
| `4010` | Volume | one byte |
| `4013` | Light strips | 1, strip, brightness, amber, red, green, blue |
| `1011` | Fault code | one byte |
| `5001`, `5002` | Wi-Fi name and password | text |
| `5012` | Connection state | 16 bits, high byte first; 204 is finished |

See `device-specs/devices/dimplex-flame-connect.yaml` for the full spec.

## How sure are we?

The characteristic numbers, sizes and layouts are clear in the vendor's app. We have not seen them on
a fire. What a fire advertises is a guess, so choose it from a list by its ID. The ranges of height,
volume and brightness are not known.

## References

- [Dimplex Optimyst Linear owner manual](https://www.dimplex.com/sites/g/files/emiian436/files/2023-03/7216400100R02_OLF_Eng.pdf)
- [Dimplex Ignite XL Bold user guide](https://www.dimplex.com/sites/g/files/emiian436/files/2022-05/Ignite%20XL%20Bold%20-%20Installation%20%26%20User%27s%20Guide.pdf)
- [flameconnect](https://github.com/deviantintegral/flameconnect)
