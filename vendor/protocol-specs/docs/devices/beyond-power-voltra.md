# Beyond Power VOLTRA I

> **Status**: Research (untested — no hardware run by this project)
> **Protocol**: BLE
> **Manufacturer**: Beyond Power
> **Manufacturer Status**: Active

## Overview

The VOLTRA I is a digital strength trainer: a motor applies cable resistance in
pounds. The phone is the central, and all control and telemetry ride one vendor
GATT service as a 0x55-framed parameter protocol. Three independent community
clients (a Home Assistant integration, an Android controller, and a Node SDK)
implement it. The machine-readable spec is
[`beyond-power-voltra.yaml`](https://github.com/…/device-specs/devices/beyond-power-voltra.yaml).

## Protocol summary

- **Service** `e4dada34-0867-8783-9f70-2ca29216c7e4`: the app writes framed
  commands to the transport characteristic (`a010…`); the device answers and
  streams on the command characteristic (`55ca…`).
- **Frame**: `0x55 | length | type | crc8 | sender | receiver | seq(u16) |
  version | command | payload | crc16`. The header CRC-8 (poly 0x31, init 0xEE,
  reflected) covers the first three bytes; the CRC-16 trailer (poly 0x1021, init
  0x496C, reflected, little-endian) covers the rest. Both are transcribed and
  checked against the official 5 lb frame in
  `tests/test_beyond_power_voltra_spec.py`.
- **Commands**: parameter read `0x0F`, parameter write `0x11`. Key parameters
  include target load (`0x3E86`, 5–200 lb), load/unload (`0x3E89`), chains,
  eccentric, workout state, damper and resistance-band force. Loading and
  limit-moving writes are flagged advanced.
- **Session**: a ~5 s handshake/bootstrap must be sent after connect or the
  device disconnects (GATT status 19). Request MTU 517.

Because the two CRCs are non-standard-init variants the current command schema
cannot express, no entities are bound: `protocol_details` carries the full frame
builder, both CRCs, the parameter registry, the bootstrap and a confirmed test
vector, and a client implements its own frame builder.

## Safety

Loading engages the motor and pulls the cable to the current target weight at
once. Set the weight first, keep a person on the handle, start small, and keep a
way to cut power. The Home Assistant client deliberately locks control until it
has parsed a valid response frame.

## How sure are we?

- **Confirmed (by us)**: both CRC algorithms and the 5 lb target-load write,
  reproduced locally against the official frame.
- **Reported**: the GATT map, the parameter registry, the telemetry families and
  the bootstrap, from three independent clients citing PacketLogger captures.
- **Fuzzy**: the OTA transport/format (Wi-Fi, not captured over BLE), whether
  bootstrap constants are device- or session-specific, and the full semantics of
  the isometric/rowing/custom-curve telemetry.

## References

- dylanmaniatakes/Beyond-Power-HomeAssistant; Beyond-Power-Voltra-Android
- HJewkes/voltra-node-sdk
- Beyond Power — VOLTRA I technical specifications
