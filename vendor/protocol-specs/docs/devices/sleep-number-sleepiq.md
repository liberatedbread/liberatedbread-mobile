# Sleep Number Smart Bed (SleepIQ)

> **Status**: Spec Available (unverified)
> **Protocol**: BLE (two separate protocols)
> **Manufacturer**: Sleep Number
> **Manufacturer Status**: Active — protocol closed, Sleep Number app in the stores

## Overview

These air beds have adjustable firmness. Some also have a moving base, lights,
foot warming and cooling. Bluetooth control needs no account and no Wi-Fi.
This project has not tested a bed.

!!! danger "A moving base can trap someone"
    Move the bed only when you can see all of it. Keep the stop command ready.
    An answer to a move command does not mean the bed arrived or that the way
    is clear. Never move a bed from a schedule or from another room.

## Hardware

| Beds | Service | Protocol |
|------|---------|----------|
| Climate360, newer FlexFit | `09d23fae-90e6-44c2-95b6-0b3d0f1abf25` | Framed text |
| 360, i8, FlexFit 2 | `ffffd1fd-388d-938b-344a-939d1f6efee0` | Binary frames |

Choose by service. The model name does not decide it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, for local control |
| Method | `ble_direct` |
| Advertised | One of the two services above |
| Passphrase protection | unknown |
| Confidence | medium |

**Factory reset**: unknown. The guides describe unplugging a base for
30 seconds as a restart.

## Pairing

Newer beds need a Bluetooth bond, and no PIN has been seen. Read the session
number before you enable notifications. All zeros means too many connections:
try later and keep the bond. Each adapter or proxy needs its own bond.

Older beds use a bind frame with a random number that the client keeps.

## Protocol Summary

### Newer beds

```
"fUzIoN" | total length u32 LE | text | CRC-32 u32 LE
```

The text is four letters, a space and the values. `SYCG` asks what the bed
has. `SNCG left` reads the left firmness, and `UBLS low 60` sets the light.
Answers start `PASS:` or `FAIL:`. `ACHA` stops every motor.

### Older beds

```
16 16 | node | client u16 | bed u16 | node | client u16 | function | side+length | data | checksum u16
```

The checksum is a running sum of running sums, kept to 16 bits. Node `02` is
the pump, `42` the base and `52` the stop and short text settings.

!!! warning "Move commands are marked advanced"
    The spec lists them but binds none of them to a control.

`tests/test_sleep_number_sleepiq_spec.py` checks both frame formats.

See `device-specs/devices/sleep-number-sleepiq.yaml` for the full
machine-readable spec.

## How sure are we?

- **Reported, from one source**: both protocols come from one open integration
  that took them from the vendor app. Our own read of the app agrees on the
  services, the start order, the frame marker, the checksum and the bind.
- **Not proven on a bed**: the integration's authors say the newer controls
  still wait for a hardware test. Some owners report failed sessions through
  Bluetooth proxies.
- **Unknown**: the preset timer's unit, the advertised names, and whether a
  phone needs the bed to be in its pairing mode.

## References

- [ha-adjustable-bed](https://github.com/kristofferR/ha-adjustable-bed)
- [ha-adjustable-bed: Sleep Number notes](https://github.com/kristofferR/ha-adjustable-bed/blob/master/docs/beds/sleep_number.md)
- [Smart bed user guide, 10-2024](https://support.sleepnumber.com/hc/article_attachments/40940648394519)
- [Climate360 user guide, 09-2023](https://support.sleepnumber.com/hc/article_attachments/40940923006743)
