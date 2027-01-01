# Pure Electric scooter (current ZYD app)

> **Status**: Research (untested — no hardware run by this project)
> **Protocol**: BLE
> **Manufacturer**: Pure Electric Limited
> **Manufacturer Status**: Active

## Overview

Pure Electric's current scooters talk to the "Pure Electric" app
(`com.zydtech.Pure`) over BLE through a generic ZYD controller stack. The
machine-readable spec is
[`pure-electric-scooter.yaml`](https://github.com/…/device-specs/devices/pure-electric-scooter.yaml).
Gen 1 / Gen 2 scooters use a different, older app and protocol that this spec
does **not** cover.

## Protocol summary

- **Identity**: advertised name begins `ZYD_`, paired with the two service
  UUIDs (`require_name_and_service`).
- **Two channels**: a data service `0000f1f0` (`f1f1` TX / `f1f2` RX) and a
  command service `0000f2f0` (`f2f1` TX / `f2f2` RX). Plus Device Information
  (`180A`).
- **Framing**: MODBUS-style frames with a CRC-16/MODBUS trailer (low byte
  first); header constants — monitor `0xAB` (overridable), transfer `0xA5`, ESC
  `0x01` — with 16-byte info and 80-byte full frames and a 200-byte MTU target.
- **Telemetry**: the monitor reply's byte offsets and scaling are in the spec
  (gear, battery, speed, voltage, current, ESC/motor temperature, trip/total
  mileage, and a switch word for headlight, cruise, lock, etc.).
- **Writes**: a 10-byte monitor write carries the switches and speed caps; a
  register file (function `0x17`) carries motor/battery parameters; text `AT+`
  commands carry the PIN check/set, rename and toggles; and command `0x50` is
  the firmware transfer. All are in the spec's `protocol_details`, marked
  advanced, **not offered as commands and not bound to an entity** — nothing was
  captured.

## How sure are we?

- **Reported**: the `ZYD_` name, the two service/characteristic pairs, the
  framing (CRC-16/MODBUS, header `0xAB`), the telemetry offsets and scaling, and
  the control, parameter, PIN and firmware write layouts — all from the ZYD BLE
  library in the current app, but none captured on hardware. The writes are
  documented as advanced and are not offered as commands or bound to an entity.
- **Fuzzy / unknown**: whether the offsets and writes hold on a real scooter;
  the exact current model names; the PIN default; the firmware image format on
  disk and any device-side integrity check.

## References

- Pure Electric official app / connection guide
