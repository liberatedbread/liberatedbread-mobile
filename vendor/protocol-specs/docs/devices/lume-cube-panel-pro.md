# Lume Cube RGB Panel Pro (V1, and 2.0 with firmware V0.C)

> **Status**: Identify-only (untested)
> **Protocol**: BLE (Telink mesh, encrypted)
> **Manufacturer**: Lume Cube
> **Manufacturer Status**: Active

## Overview

Lume Cube's RGB Panel Pro video lights on Telink's older, private Bluetooth mesh. A client logs in with a mesh name and password and sends encrypted packets.

Some Panel Pro 2.0 units use standard Bluetooth Mesh instead. Look at the services: with `1910` it is this page, with `1827` or `1828` it is [the other one](lume-control-mesh-lights.md).

The machine-readable spec is `device-specs/devices/lume-cube-panel-pro.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Models | RGB Panel Pro V1; RGB Panel Pro 2.0 with firmware V0.C |
| Name | `telink_mesh1` when new |
| Service | `00010203-0405-0607-0809-0a0b0c0d1910` |
| Company number | `0x0211` (Telink). Other makers use it too |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Use the values the Lumecube app gave the panel, or log in to a new panel with the factory values and write your own.

1. If the app has set the panel up: read the mesh name from the Bluetooth name. The password is the app's fixed one, 4rfv5tgb.
2. If the panel is new: log in with telink_mesh1 and 123, then write a new name and password. Use the records in protocol_details.set_network. The read gives 07.

**Factory reset:** No button steps were found. Would bring back telink_mesh1 and 123.

**Rebinding:** A client that knows the name and password can always log in.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer` |
| Bonding | none |
| Confidence | medium |

No Bluetooth pairing. The mesh login is the gate.

## Protocol Summary

The login and encryption are the same as in [GE Cync](ge-cync-ble-mesh.md). V1 and 2.0 take different commands. The messages below are before encryption.

| Command | Message | What it does |
|---------|---------|--------------|
| `v1_turn_on` | `00 00 d0 11 02 01 00 00` | Panel Pro V1: on. |
| `v1_turn_off` | `00 00 d0 11 02 00 00 00` | Panel Pro V1: off. |
| `v1_set_brightness` | `00 00 d2 11 02 {level}` | Panel Pro V1: brightness. |
| `v1_set_color` | `00 00 e2 11 02 04 {red} {green} {blue} {level}` | Panel Pro V1: color and brightness. |
| `v1_set_white` | `00 00 e2 11 02 05 {temperature} {level}` | Panel Pro V1: white and brightness. |
| `v2_turn_on` | `ff ff d0 11 02 01` | Panel Pro 2.0 (V0.C): on. |
| `v2_turn_off` | `ff ff d0 11 02 00` | Panel Pro 2.0 (V0.C): off. |
| `v2_set_color` | `ff ff e2 11 02 04 {red} {green} {blue}` | Panel Pro 2.0 (V0.C): color. |
| `v2_set_white` | `ff ff e2 11 02 06 {temperature} {level}` | Panel Pro 2.0 (V0.C): white and brightness. |
| `v1_scene` | `00 00 e2 11 02 0a {scene}` | Panel Pro V1: scene 1 to 4. **Advanced.** |
| `v1_strobe_off` | `00 00 e2 11 02 80 00 00` | Panel Pro V1: stop the strobe. |
| `v1_forget_network` | `00 00 e3 11 02 01` | Panel Pro V1: leave the app's mesh. **Advanced.** |
| `v2_effect` | `ff ff e2 11 02 0a {effect} {speed} {level}` | Panel Pro 2.0 (V0.C): an effect. **Advanced.** |
| `v2_get_status` | `ff ff da 11 02` | Panel Pro 2.0 (V0.C): ask for the state. The answer is a db packet. |

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Each version works for the author of one open client. The vendor app agrees for V1.

**Maybe**

- Any one panel: each version rests on a single client.
- Which Panel Pro 2.0 units use this protocol.
- Effect 4 on the 2.0.

**Not known**

- Which units of the Panel Pro 2.0 use this protocol.
- How to reset a panel by hand.
- Effect number 4 on the Panel Pro 2.0.
- How the state answer marks color or white mode.
- Whether the RGB Panel Go uses this protocol.

## References

- [LumeToggle](https://github.com/tomchuk/LumeToggle)
- [lume-ambilight](https://github.com/denis0wn/lume-ambilight)
- [Panel Pro 2.0 manual](https://www.adorama.com/col/productManuals/LUPANELPRO2.pdf)
