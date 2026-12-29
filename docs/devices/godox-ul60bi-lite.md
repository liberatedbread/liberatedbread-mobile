# Godox UL60Bi Lite

> **Status**: Spec Available (untested)
> **Protocol**: BLE (Bluetooth Mesh)
> **Manufacturer**: Godox
> **Manufacturer Status**: Active

## Overview

A bi-colour video light, 2800-6500 K. It uses standard Bluetooth Mesh for setup and
encryption, and Godox's own message for brightness and colour. The spec is identify-only,
because driving the light needs a full mesh client. Other Godox lights are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (from a public client, not tried) |

Add it to a mesh as described in [Bluetooth Mesh lights](bluetooth-mesh-light.md), with no
setup code. Then add an application key and bind it to vendor model `0x0000` of company
`0x0211`. To start again, hold the power button until the light flashes.

## Pairing

No phone pairing. The mesh keys protect it, so save them.

## Protocol Summary

The message is opcode `f0 11 02` and eight bytes, the last a CRC-8/MAXIM of the other seven.

| Command | Bytes |
|---|---|
| On | `fe 00 ff ff ff ff ff 7f` |
| Off | `fe 01 ff ff ff ff ff 48` |
| 50 %, 5500 K | `f0 32 37 32 00 00 00 5d` |

For the last one, byte 1 is percent, byte 2 is kelvin / 100, byte 3 is tint (50 is neutral)
and byte 6 adds tenths of a percent.

See `device-specs/devices/godox-ul60bi-lite.yaml` for the full spec.
