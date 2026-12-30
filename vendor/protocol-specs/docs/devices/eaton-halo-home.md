# Eaton HALO Home

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Cooper Lighting Solutions (formerly Eaton)
> **Manufacturer Status**: Unsupported

## Overview

Downlights, floodlights, bulbs, dimmers and switches in a Bluetooth mesh. Any one light passes
messages on to the rest. It is CSRmesh, not the Bluetooth SIG's mesh.

**Save your passphrase now.** The lights work without the cloud, but the mesh passphrase is
only available there, and one client's author expects it to close around November 2028.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Fetch the passphrase once |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

For lights already set up in the vendor's app: sign in to `https://api.avi-on.com` with that
account and save the passphrase and the light and group numbers. A public client does this for
you. Then connect to any light named `Avi-on`. Adding new lights is not covered.

## Pairing

None. The passphrase protects the messages; anyone who has it can control every light.

## Protocol Summary

A message body is encrypted, signed and split over two characteristics,
`c4edc000-9daf-11e3-8003-00025b000b00` (first 20 bytes) and `...-8004-...` (the rest).

- **Key**: SHA-256 of the passphrase and `00 4d 43 50`, reversed, first 16 bytes.
- **Packet**: sequence (3 bytes), source `00 80`, body in AES-128-OFB, 8-byte signature, `ff`.
- **Body**: light number, `73`, 0 to write or 1 to read, what, group number, `00`, value.

| What | Value |
|---|---|
| `0a` | Brightness, 0 to 255. There is no separate on or off |
| `1d` | `01` and the colour temperature in kelvin, high byte first |
| `27` | Temperature inside the light, °C (read only) |

See `device-specs/devices/eaton-halo-home.yaml` for the full spec.

## References

- [ha-halo-home](https://github.com/tinic/ha-halo-home)
- [halohome](https://github.com/nayaverdier/halohome)
