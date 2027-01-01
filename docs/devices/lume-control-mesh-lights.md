# Lume Cube lights for Lume Control (Tube Light, Cube XL, Panel Pro 2.0)

> **Status**: Identify-only (untested)
> **Protocol**: BLE (Bluetooth Mesh, maker messages)
> **Manufacturer**: Lume Cube
> **Manufacturer Status**: Active

## Overview

Lume Cube video lights that use the Lume Control app. They are on standard Bluetooth Mesh. The app makes the keys on the phone, with no account. It does not use the standard light messages. It sends its own.

The machine-readable spec is `device-specs/devices/lume-control-mesh-lights.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Models | Tube Light Mini, L and XL; Lume Cube XL; Panel Pro 2.0 |
| Services | `1827` before setup, `1828` after |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Join the light to a mesh with no code (No OOB), then bind the app key. See bluetooth-mesh-light for the steps.

1. Turn the light on with its mesh setting reset.
2. Join it, give it an address, add the app key and bind it to the maker's model.

**Factory reset:** User reviews speak of a Bluetooth reset on the light. The menu steps for each model were not written down. The light leaves its mesh and can be set up again.

Reset Bluetooth in the light's own menu (source: An App Store review of Lume Control from 2026-06-18. No steps are given there):

1. Look for a Bluetooth reset in the light's menu or manual and run it. The light can be found as a new light.

**Rebinding:** A client with the mesh keys can connect again. A client without them must reset the light.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer` |
| Bonding | none |
| Confidence | medium |

Joining the mesh is the pairing.

## Protocol Summary

Joining the mesh, keys and encryption are in [Bluetooth Mesh lights](bluetooth-mesh-light.md). Then send one of these messages with the app key:

| To | Message number on the air |
|----|----|
| One light | `c11709` |
| Group | `c21709` |
| All | `c31709` |

The payload is a function number and six bytes of values, filled with `00`:

| Number | Function | Values |
|--------|----------|--------|
| `00` | ask for the state | none |
| `01` | power | 1 on, 0 off |
| `02` | brightness | level, probably 0 to 100 |
| `03` | strobe | one byte, scale not known |
| `10` | white | kelvin (2 bytes, high byte first), brightness, green-magenta shift times 10 |
| `11` | hue | hue (2 bytes, high byte first), saturation, brightness |
| `12` | color channels | red, green, blue, white, yellow, brightness |
| `13` | effect | effect number, brightness, strobe. Effect 8 is off. |

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- The function list, read from the vendor app's code.

**Maybe**

- Everything on the air. Nobody is known to have sent these from another client.
- The payload length. Probably 7 bytes. If a light ignores them, try 9, with `00 00` in front.

**Not known**

- The layout of the answer message.
- Whether the payload is 7 or 9 bytes.
- The names of the effects.
- The reset steps for each light.
- Which Panel Pro 2.0 units use this mesh.

## References

- [Lume Control app](https://lumecube.com/pages/lume-control-app)
- [Telink mesh handbook](https://doc.telink-semi.cn/doc/en/software/res/sdk/ble_mesh/sig_mesh_en/sig_mesh_en/)
