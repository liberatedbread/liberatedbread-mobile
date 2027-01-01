# Ampler e-bike

> **Status**: Spec Available (from app code; untested)
> **Protocol**: BLE
> **Manufacturer**: Ampler Bikes (insolvent)
> **Manufacturer Status**: Unsupported

!!! warning
    Some commands move the bike or change the motor assist. A motor
    calibration can spin the rear wheel. Send them only with the bike held
    safely and with the owner's agreement.

## Overview

A motor-assist bicycle. The app reads battery, range and assist settings over
Bluetooth, and can change the lights, lock, assist level and more.

Two generations share one design. The app picks one by the battery
characteristic it finds, not by the model name:

| Generation | Services |
|---|---|
| Newer (G2) | `fa5b81a0…` / `fa5b81a1…` / `fa5b81c0…` |
| Older (G1) | `340d1523…` |

## Setup and Pairing

Every control needs the bike unlocked first with an owner key, written to the
auth characteristic. Newer bikes use the owner's account id, which comes from
the vendor's account system and may not outlast the company. Older bikes use an
8-byte key; with none stored, the app pairs by writing eight bytes of `EE`.
The reply `owner ok` means success. Older bikes may also answer `ok` or
`AUTHORIZED`.

## Protocol

Newer bikes, once unlocked:

| Characteristic | Use |
|---|---|
| `fa5b81a6…` | Battery: byte 6 is the percent |
| `fa5b81b1…` | Range: whole value, little-endian, km |
| `fa5b81a5…` | Lights: `01 00` off, `01 01` on |
| `fa5b81a3…` | Assist mode: one byte, 0–2 |
| `fa5b81a8…` | Lock: one byte, 1 is locked |
| `fa5b81ac…` | Charge cycles at byte 0, battery firmware at byte 10, both 16-bit little-endian |
| `fa5b81b2…` | Restart the firmware: the word `reset` |
| `fa5b81d2…` | Calibrate: `00` the torque sensor, `01` the motor |

Older bikes take all three maintenance commands on `340d1548…`: `02` restarts
the firmware, `03` calibrates the torque sensor, `04` calibrates the motor.

Assist levels are six bytes (speed, power, gain, twice). The spec gives the
scaling the app uses.

## How sure are we?

**Well supported:** the two service families, the battery and range decode, and
the shapes of the light, lock, assist, GNSS, reset and calibration commands.
All are read from the app.

**Maybe:**

- The assist-mode labels. The app's code was read as compiled assembly; the meanings are a best guess.
- The assist-level scaling. The exact rounding may be off by one.
- Which model is a newer bike and which is older.

**Not known:**

- Whether a newer bike accepts a new owner now the vendor is insolvent. Without an accepted key, the control writes are refused.
- Whether an older bike that already has an owner still accepts the fixed key.
- The motor metrics, faults and recaps layouts.

## References

- [Ampler owner's guide](https://amplerbikes.com/pages/owners-guide)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/ampler-ebike.yaml)
