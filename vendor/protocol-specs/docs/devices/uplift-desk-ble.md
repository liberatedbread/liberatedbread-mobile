# Uplift / Jiecang BLE standing desk

> **Status**: Research (untested — no hardware run by this project)
> **Protocol**: BLE
> **Manufacturer**: Jiecang (white-label control box; retailed as Uplift Desk)
> **Manufacturer Status**: Active

## Overview

A motor-driven sit/stand desk. A BLE adapter on the Jiecang control box accepts
movement and preset commands and reports height. The same control box reaches
other Jiecang-based desks (Desky shares the characteristics), so the identity is
best read as "a Jiecang-family desk". The machine-readable spec is
[`uplift-desk-ble.yaml`](https://github.com/…/device-specs/devices/uplift-desk-ble.yaml).

## Protocol summary

- **Characteristics**: command `0000fe61-…` (write), notify `0000fe62-…`.
- **Frame**: `0xF1 0xF1 | opcode | length | payload | checksum | 0x7E` for
  commands (`0xF2 0xF2` for notifications). The checksum is
  `(opcode + length + sum(payload)) mod 256`, transcribed and checked in
  `tests/test_uplift_desk_ble_spec.py` against the `move_up` frame
  `F1 F1 01 00 01 7E`.
- **Commands**: up, down, save/go-to preset 1 and 2, request limits, and the
  advanced ones — set max-height limit, set calibration offset, set
  constant-touch mode — which move a limit the user cannot see.

## Safety

Movement is unauthenticated: any in-range client can move any desk, with no
target selection or confirmation in the protocol. A client must gate movement
behind a deliberate user action. The advanced limit/calibration commands can let
the desk drive into an obstruction.

## How sure are we?

- **Reported**: the characteristics, frame format, checksum and the basic
  opcodes, from the unofficial `librick/uplift-ble` library (reverse-engineered
  from the Uplift Android app).
- **Fuzzy / hypothesis**: the payload layout of the limit/calibration commands,
  the height reading's offset and unit in the notify frame, the advertised name,
  and whether movement is one-shot or must be repeated.

## References

- `librick/uplift-ble` (unofficial Python library)
