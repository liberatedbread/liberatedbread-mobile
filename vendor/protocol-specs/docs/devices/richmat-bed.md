# Richmat HJ adjustable bed

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth LE
> **Manufacturer**: Qingdao Richmat Intelligence Technology
> **Manufacturer Status**: Active

## Overview

A BLE control box for motorised adjustable beds and recliners, sold under many mattress brands.
The phone connects without pairing and writes key codes. Which GATT service a given
box exposes depends on its radio module; a client tries the variants in turn.

Machine-readable spec: `device-specs/devices/richmat-bed.yaml`. Where this page and the spec
disagree, the spec wins.

!!! warning
    These commands move a motorised bed frame. Keep limbs, pets and cables clear, and take care
    with memory-recall and continuous-drive commands near pinch points.

## Identifying a base

The app matches by the first characters of the advertised name. Concrete prefixes include
`200I`, `400I`, `800I`, `208A14`, `209A05`, `FC200`, `MPE_HJ…` and the Leggett & Platt build
`L&P-ADJBED`. Most names begin with a four-character layout code, two letters or digits and then
`RM`, such as `QRRM` or `A8RM`. A base may also advertise under a mattress brand's own name, so confirm by the
GATT services.

## Command frame

Boxes with the Nordic UART service take **one raw byte**, the key code. The other variants take five
bytes: `0x6E, command, arg1, arg2, checksum`. The checksum is the low 8 bits of the sum of
the first four bytes.

For a key press the command is `0x01`, `arg1` is the press mode (normally 0) and `arg2` is a key
code. Examples:

- End of movement: `6E 01 00 6E DD` (0x6E+0x01+0x00+0x6E = 0xDD).
- Alarm: `6E 08 01 01 78`.

Representative key codes (hex): head up/down `24`/`25`, foot up/down `26`/`27`, flat `31`,
zero-gravity recall `45`, memory-1 recall `2E`, massage off `47`, under-bed light toggle `3C`.

!!! warning "Nordic UART boxes can use older codes"
    For about 20 layouts the app sends different codes on Nordic UART boxes. Head up is then `34` or
    `35`, not `24`, and `38` moves both motors on some and the head on others. The layout code in
    the name decides; the tables are in the spec.

## How sure are we?

**Reported (read from the app, cross-checked against two open clients)**: the 5-byte frame, its
checksum, the GATT service variants, and the representative key codes.

**Fuzzy / maybe**:

- The full key-code set differs per model/interface code; only a representative subset is listed.
- The notification/status frame layout (`6E90`, `6E08`, `6E94`…) and its units are a hypothesis.
- Nobody here has checked on a base that no pairing is needed.
