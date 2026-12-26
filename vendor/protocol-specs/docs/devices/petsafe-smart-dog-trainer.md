# PetSafe SMART DOG Trainer

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: PetSafe (Radio Systems Corporation)
> **Manufacturer Status**: Active (app last updated in 2020)

!!! warning "Static is an electric pulse"
    Start at level 1 and use the lowest level the dog notices. The vendor app stops
    continuous static after about 10 seconds. That limit is in the app and may not be
    in the collar, so any other client has to enforce it.

## Overview

The PDT00-15748 is a training collar without a handheld remote. A phone makes it
beep, vibrate or give a static pulse over Bluetooth, with no account. PetSafe's
Wi-Fi feeders and litter boxes work differently and are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No network setup; choose a PIN the first time |
| Method | `ble_direct` |
| Advertised name | `PetSafe Smart Dog Trainer` |
| Confidence | medium (vendor app and manual, not tried) |

**Resetting the PIN**: turn the collar on, wait about 5 seconds for the green light
to flash, then immediately hold the on/off button. Keep holding while it turns
off, until the green light flashes 5 times with 5 short beeps. Turn it on again and
choose a new PIN.

## Pairing

There is no Bluetooth pairing prompt. The collar checks a four-digit PIN itself,
and only one phone can be connected at a time.

1. Turn on indications on `0e7ad781-b043-4877-aae2-112855353cc3`, then on `…cc2`.
2. Write `55 33 3d` to `…cc3`. The answer is `30` (no PIN) or `31` (PIN set).
3. Write the PIN to `…cc2`: `55 37 37` and four ASCII digits. To set a new one,
   write `55 39 37`, the digits, and their 16-bit sum, high byte first.
4. `32` means carry on, `33` wrong PIN, `34` locked out, `35` new PIN saved, `36`
   not saved.
5. After `32`, write `55 33 39` to the command characteristic. A 12-byte serial
   number on `…cc2` means the collar is unlocked.

## Protocol Summary

Commands go to `e7add780-b042-4876-aae1-112855353cc1`, without response:

| Action | Bytes |
|---|---|
| Tone | `55 36 31 31 31 30` |
| Vibrate | `55 36 31 33 33 30` |
| Static, level 1–15 | `55 36 31 32 33` and `30` + level, so `31` to `3f` |

One write is one short action. To hold, repeat it every 333 ms; to stop, stop
sending. There is no stop command.

The battery level is a little-endian 32-bit number on
`52534300-6822-5570-6886-123456789abc` (read, then notify).

See `device-specs/devices/petsafe-smart-dog-trainer.yaml` for the full spec.

## References

- [Operating guide (PDF)](https://www.petsafe.net/media/manuals/PDT00-15748_Smart_Dog%C2%AE_Trainer_Manual.pdf)
