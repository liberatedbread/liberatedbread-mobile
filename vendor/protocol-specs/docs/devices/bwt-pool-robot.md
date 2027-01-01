# BWT robotic pool cleaner (Tuya BLE OEM)

> **Status**: Research (identify-only, untested)
> **Protocol**: BLE (standard Tuya / ThingClips)
> **Manufacturer**: BWT Holding GmbH (hardware); Tuya / ThingClips (platform)
> **Manufacturer Status**: Active

## Overview

A cordless robotic pool cleaner built on Tuya's IoT platform — the app
(`cn.bwt.poolrobot`) embeds the ThingClips BLE SDK. The wire protocol is
therefore the **generic Tuya BLE protocol** already captured in the
`tuya-generic-device` spec, not a BWT-specific one.
The machine-readable spec is
[`bwt-pool-robot.yaml`](https://github.com/…/device-specs/devices/bwt-pool-robot.yaml).

## Why identify-only

What is specific to BWT is only the product identity and the datapoint (DP) map
— and the DP map, which carries cleaning modes and status, is tied to the Tuya
product id, which is **not** shipped in the app. Without it, no command or
telemetry can be decoded. A Tuya BLE robot also cannot be distinguished from
other Tuya BLE devices at scan time without that product id. So this spec stops
at identity and defers the protocol (GATT service `0x1910`/`0xfd50`, write
`0x2b11`, notify `0x2b10`, the Tuya frame with CRC-16/MODBUS, AES session keyed
via the cloud-issued local key) to `tuya-generic-device`.

## How sure are we?

- **Reported**: that this is a Tuya OEM build using the ThingClips BLE SDK and
  the standard Tuya transport.
- **Fuzzy / unknown**: the Tuya product id (needed for a BWT-specific match and
  the DP schema), the DP map itself, the reset/pairing-mode sequence, and
  whether any control works without the cloud-issued local key.

## References

- `tuya-generic-device` (the generic Tuya BLE protocol this inherits)
- BWT (manufacturer)
