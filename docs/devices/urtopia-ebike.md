# Urtopia smart e-bike

> **Status**: Research (untested — no hardware run by this project)
> **Protocol**: BLE (cloud-assisted binding)
> **Manufacturer**: New Urtopia, Ltd
> **Manufacturer Status**: Active

## Overview

Urtopia's connected e-bikes (Carbon 1/1S/1P, Chord, Chord X, Fusion GT, Carbon
Fold 1) pair phone-direct over BLE, but initial binding is cloud-assisted. The
app carries several protocol paths selected by generation. The machine-readable
spec is
[`urtopia-ebike.yaml`](https://github.com/…/device-specs/devices/urtopia-ebike.yaml).

## Protocol summary

- **Identity (M2/M3)**: advertised name `URTOPIA-M2-` / `URTOPIA-M3-`. The app
  matches names only. After connecting it uses the vendor service
  `14d30000-d6f4-4ac2-b071-f6f4fcdc8f27`; older bikes use the 16-bit service
  `0x00FF`. A separate "TK" path
  uses the Nordic UART Service (a post-connect route, not a scan identity).
- **Dynamic characteristics**: the M2 path selects read/write/notify
  characteristics by their GATT properties at runtime, so the concrete UUIDs
  must be captured per generation.
- **Frame envelopes**: M2/M3 — `0x4B | cmd | len(u16 LE) | payload | crc8`
  (CRC-8/MAXIM: poly 0x31 reflected, init 0x00); replies start with `0x5A`. TK —
  `0xAA | cmd | len(u32 LE) | payload | crc16 | 0xEE` with CRC-16/MODBUS over
  everything between the header and the checksum.
- **Reading settings**: M2/M3 query ids (battery, speed cap, light, power and
  others) have their own numbering, listed in `m2_m3_queries`.
- **Binding**: cloud-assisted — a device id is posted to `api.newurtopia.com`
  for a bind code, then a local hash proof. Later logins use a key derived during
  the bind, not the code itself.

## How sure are we?

- **Reported**: advertised names, the M2/M3 service, the two frame envelopes
  (M2/M3 CRC-8/MAXIM, TK CRC-16/MODBUS), the control command bytes and the bind
  handshake shape, all from the app's plain JavaScript bundle.
- **Hypothesis**: the device-control sub-opcodes (power, speed cap, lock, light,
  find, alarm) and the C1 fixed frames. They are documented in the spec's
  `protocol_details` as advanced and untested, **not offered as commands and not
  bound to any entity** — they are gated behind the cloud-assisted bind and have
  not been sent to a bike.
- **Fuzzy / unknown**: the concrete characteristic UUIDs per generation, live ride
  telemetry, the geofence and firmware opcodes, and whether an
  already-bound bike works offline after the cloud is gone.

## References

- Urtopia app download page
