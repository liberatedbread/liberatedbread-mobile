# Aiper robotic pool cleaner

> **Status**: Research (untested — no hardware run by this project)
> **Protocol**: BLE (several profiles) + AWS IoT cloud
> **Manufacturer**: Aiper (Shenzhen Aiper Intelligent)
> **Manufacturer Status**: Active

## Overview

Aiper's battery pool robots (Scuba, Seagull, Surfer, X9, IrriSense) set up and
control over BLE, with cloud models also reporting to AWS IoT. The app carries
**six** BLE profiles selected by model, so a client must identify the profile
from the advertised services before talking. The machine-readable spec is
[`aiper-pool-robot.yaml`](https://github.com/…/device-specs/devices/aiper-pool-robot.yaml).

## Protocol summary

- **Profiles**: main (`4a5ad444-…`, write/notify `4a5a54e6-…`); X9 (`10101910-…`,
  write `dfd4416e-…`, notify `9884d812-…`); E1W (Microchip transparent-UART
  `49535343-…`); IrriSense (Nordic UART Service).
- **Envelope**: JSON `{type, data, checksum}`, fragmented to the MTU. The
  checksum is a CRC-16/CCITT variant with a non-standard init `0x9966`.
- **Payload protection**: either Base64 then a repeating four-byte XOR
  (`12 34 56 78`, obfuscation only), or AES-128-CBC with a key agreed by a
  secp256r1 ECDH exchange at connect.
- **Cloud**: AWS IoT over MQTT, per-thing topics `aiper/things/{serial}/…`.
- **Firmware**: a Nordic DFU / YModem-style path (format and signing unconfirmed).

Because control is structured JSON under obfuscation, no entities are bound;
`protocol_details` documents the profiles and envelope. No confirmed frame was
available, so no checksum test vector is asserted.

## How sure are we?

- **Reported**: the six profiles, the JSON envelope, the CRC-16 variant, the
  XOR/AES schemes and the AWS IoT topic shapes, from the apps.
- **Fuzzy / unknown**: the per-model profile/obfuscation/checksum mapping, the
  JSON command/telemetry schema, a confirmed frame to assert the CRC init, the
  firmware image format, and advertised name prefixes.

## References

- Aiper support (official)
