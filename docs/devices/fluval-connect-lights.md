# Fluval lights (FluvalConnect app)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Fluval (Hagen)
> **Manufacturer Status**: Active

## Overview

Newer Fluval aquarium lights take short CBOR messages over Bluetooth. There is no password and no scrambling.

On, off, modes and levels were used on two real models by the authors of open clients.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE; some models also Wi-Fi |
| Bluetooth name | `PlantPro…`, `Roma…`, `Shaker…` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

No account or login was seen on the Bluetooth side.

1. Close the vendor app on every phone nearby.
2. Scan for the device and connect.
3. Turn on notifications.
4. Send read_all. Expect: Notifications that start with d2.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

The open clients connect without pairing. The light takes one connection at a time.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Light control `0000fff0-0000-1000-8000-00805f9b34fb` | `0000fff1-0000-1000-8000-00805f9b34fb` | notify | Status |
| Light control `0000fff0-0000-1000-8000-00805f9b34fb` | `0000fff2-0000-1000-8000-00805f9b34fb` | write, write_without_response | Command |
| Light control `0000fff0-0000-1000-8000-00805f9b34fb` | `0000fff3-0000-1000-8000-00805f9b34fb` | notify, write | Module data |
| Light control `0000fff0-0000-1000-8000-00805f9b34fb` | `0000fff6-0000-1000-8000-00805f9b34fb` | write, notify | Module text commands |
| Wi-Fi models: control `facebd00-7261-6262-6974-696f74626c65` | `facebd80-7261-6262-6974-696f74626c65` | write, notify | Command and reply |
| Wi-Fi models: control `facebd00-7261-6262-6974-696f74626c65` | `facebd01-7261-6262-6974-696f74626c65` | write | Write |
| Wi-Fi models: control `facebd00-7261-6262-6974-696f74626c65` | `facebd02-7261-6262-6974-696f74626c65` | read | Read |

### Commands

| Name | Bytes (hex) or text | What it does | Evidence |
|---|---|---|---|
| `on` | `d1 a1 02 f5` | Turn the light on. | reported |
| `off` | `d1 a1 02 f4` | Turn the light off. | reported |
| `mode_manual` | `d1 a1 01 00` | Manual mode. | reported |
| `mode_auto` | `d1 a1 01 01` | Automatic mode. | reported |
| `mode_pro` | `d1 a1 01 02` | Pro mode. | reported |
| `read_all` | `d0 ff` | Ask for everything. | reported |
| `effect_off` | `d1 a1 0e 00` | Stop the effect. | reported |
| `effect_1` | `d1 a1 0e 01` | Start effect 1. | reported |
| `effect_2` | `d1 a1 0e 02` | Start effect 2. | reported |
| `effect_3` | `d1 a1 0e 03` | Start effect 3. | reported |
| `effect_4` | `d1 a1 0e 04` | Start effect 4. | reported |
| `set_levels` | `d1 a6 03 18 {c1} 04 18 {c2} 05 18 {c3} 06 18 {c4} 07 18 {c5} 0e 00` | Set all five channels and stop any effect. | hypothesis |
| `find` | `d1 a1 18 34 64 66 69 6e 64` | Make the light flash. | reported |
| `set_clock` | `cd {year} {month} {day} {weekday} {hour} {minute} {second}` | Set the clock. | reported |

On a Plant Pro the five channels are red, blue, cool white, warm white and amber. Effect names differ
by model; the spec lists both.

See `device-specs/devices/fluval-connect-lights.yaml` for every field.

## How sure are we?

Well supported:

- On, off, the three modes and single channel levels. Open authors tested them on a Plant Pro 4.0 and a Roma & Shaker 2.0.

Maybes:

- What `set_levels` does on a Roma or Shaker. They have four channels: red, green, blue, white.
- `set_levels` as written. It uses a longer number form than the clients do.
- The Wi-Fi models. Only the app names their service.

Still unknown:

- Everything about the Wi-Fi models beyond key names.
- The pumps, feeders, sockets and hubs that the same app controls.

## References

- [hass-fluval-connect](https://github.com/LordOfPolls/hass-fluval-connect)
- [fluval-plant-pro-4-homeassistant](https://github.com/cryystyy/fluval-plant-pro-4-homeassistant)
