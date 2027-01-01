# Leggett & Platt adjustable beds

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Leggett & Platt
> **Manufacturer Status**: Active

## Overview

Electric bed bases that raise the head, foot, pillow and lower back. They are sold under many
mattress brands. The control box decides the protocol.

!!! danger "Moving bed"
    Check under the bed before each move. Keep `STOP` ready. Do not run moves on a timer.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

**Factory reset**: No user reset was found. The app knows wipe commands, which are not given as commands here.

## Pairing

Pairing required: Yes. Security mode: `unknown`. From the Prodigy CE guide. On the Okin box, reading 62741625 starts the pairing.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `45e25100-3171-4cfc-ae89-1d83cf8d8071` | Text commands | service |
| `45e25101-3171-4cfc-ae89-1d83cf8d8071` | Commands | write |
| `45e25102-3171-4cfc-ae89-1d83cf8d8071` | Answers 1 | notify |
| `45e25103-3171-4cfc-ae89-1d83cf8d8071` | Answers 2 | notify |
| `62741523-52f9-8864-b1ab-3b3a8d65950b` | Okin keys | service |
| `62741525-52f9-8864-b1ab-3b3a8d65950b` | Keys | write |
| `62741625-52f9-8864-b1ab-3b3a8d65950b` | Pairing | read |

### Maker's own box

Plain text on `45e25101`: `M :0:` raises the head, `M 0::` lowers it, `STOP` stops. `MEM 0` goes
flat, `MEM 1` is unwind, `2` sleep, `3` wake up and `4` relax.

### Okin box

`04 02` and a key code on `62741525`. Repeat the message as long as the key should be held.

### Richmat box

See [Richmat beds](richmat-bed.md).

See `device-specs/devices/leggett-platt-bed.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the two services and the stop, move, flat and light commands
- **Maybe**: Okin key 0x10000: a fourth memory or anti-snore
- **Maybe**: motor numbers 4 to 7
- **Maybe**: whether a move stops by itself if the phone goes away
- **Unknown**: The answers to GET STATE.
- **Unknown**: Position digits after 4.
- **Unknown**: Colour number forms.
- **Not tested**: none of this was run on a device by this project.

## References

- [Prodigy CE app guide](https://lpadjustablebeds.com/document/load/prodigy-ce-app-guide-1.pdf)
- [ha-adjustable-bed](https://github.com/kristofferR/ha-adjustable-bed)
- [smartbed-mqtt](https://github.com/richardhopton/smartbed-mqtt)
