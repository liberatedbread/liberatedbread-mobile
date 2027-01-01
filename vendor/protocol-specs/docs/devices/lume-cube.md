# Lume Cube 1.0 / 2.0 / Air

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Lume Cube
> **Manufacturer Status**: Active

## Overview

Small waterproof photo and video lights. A client connects and writes four bytes. There is no login and no pairing. The vendor app asks for an email and a serial number, but the light does not check them.

Panels, tubes and the Cube XL are different: see [RGB Panel Pro](lume-cube-panel-pro.md) and [Lume Control lights](lume-control-mesh-lights.md).

The machine-readable spec is `device-specs/devices/lume-cube.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Models | Lume Cube 1.0, 2.0 and Air |
| Name | Starts with `LumeCube` |
| Service | `33826a4c-486a-11e4-a545-022807469bf0` |
| Characteristic | `33826a4d-486a-11e4-a545-022807469bf0` |
| Battery | Standard battery level |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Turn Bluetooth on at the light, connect and write.

1. Press the right (Flash) button to turn Bluetooth on. This is for the original Cube.
2. Connect and write a command.

**Factory reset:** No reset was found. Nothing seems to be stored.

**Rebinding:** Any client can connect at any time.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | none |
| Confidence | medium |

Anyone in range can control the light.

## Protocol Summary

Every command is four bytes.

| Command | Message | What it does |
|---------|---------|--------------|
| `turn_off` | `fc a0 00 00` | Light off. |
| `turn_on` | `fc a1 {level} 00` | Steady light at a level, with no timer. |
| `turn_on_timed` | `fc a1 {level} {timer}` | Steady light that goes off by itself. |
| `strobe` | `fc d1 {level} {rate}` | Flash again and again. **Advanced.** |
| `flash` | `fc f0 {power} {time}` | One flash. |
| `light_trigger_on` | `fc c0 01 00` | Flash when another flash is seen. |
| `light_trigger_off` | `fc c0 00 00` | Stop flashing with other flashes. |
| `dive_mode_on` | `fc c0 03 00` | Dive mode on. What it changes is not written down. |
| `dive_mode_off` | `fc c0 02 00` | Dive mode off. |

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- On, off and brightness. Two vendor apps and two open clients agree, and both clients worked on real lights.

**Maybe**

- Strobe, flash, light trigger and dive mode. From the vendor apps only.
- That the Life Lite is the same.

**Not known**

- Whether the light sends anything by itself.
- What dive mode does.
- Whether the Life Lite is the same.
- How the firmware is updated.

## References

- [Reverse Engineering a LumeCube](https://www.discretecosine.com/reverse-engineering-a-lumecube/)
- [Lume Cube Air on and off](https://gist.github.com/ayman/cc45be4bf30994f4c7c42b77bac300e1)
- [Original Lume Cube quick start](https://images-eu.ssl-images-amazon.com/images/I/51Ey5V-IlLS.pdf)
- [Which app for which light](https://help.lumecube.com/en-US/what-apps-can-i-use-with-my-lume-cube-products-321666)
