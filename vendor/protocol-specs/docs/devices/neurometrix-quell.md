# NeuroMetrix Quell and Quell 2.0

> **Status**: Spec Available (unverified, no control bound)
> **Protocol**: BLE (vendor services with a serial-based byte rotation)
> **Manufacturer**: NeuroMetrix (electroCore)
> **Manufacturer Status**: Hardware discontinued; the Quell Relief app was still listed in late 2026

## Overview

Quell is a band worn below the knee that stimulates nerves with electrical
pulses. This page covers QE-001 and QE-002 (Quell classic) and QE-020 (Quell
2.0). The prescription Quell Fibromyalgia and Quell Flex are not covered.

!!! danger "This device passes current through the body"
    Do not use it with a pacemaker, a defibrillator or another implanted
    electronic device. Send a command only when the wearer has just asked for
    it. Keep the physical stop in reach: **four clicks** on a classic Quell,
    a **firm double tap** on a Quell 2.0.

## Hardware

| Property | Quell classic | Quell 2.0 |
|----------|---------------|-----------|
| Models | QE-001, QE-002 | QE-020 |
| Radio | Bluetooth 4.0 (BLE113 module) | Bluetooth LE 4.2 (nRF52832) |
| FCC ID | `QOQBLE113` (module) | `XUL-QUELL2-0` |
| Works without the app | Yes | Only if Automatic Start was set before |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No provisioning. A Quell 2.0 needs calibration in the app |
| Method | `ble_direct` |
| Advertised | Service `75000d1f-1000-40f7-8204-ee627068ec88` |
| Confidence | low |

**Factory reset**: unknown. To move a unit to another phone, un-pair it in
the app's settings.

## Pairing

Unknown. Both manuals list Bluetooth encryption, but no bonding step was seen
in the app. On a classic, hold the button for about ten seconds on the charger
to turn Bluetooth off or on.

## Protocol Summary

UUIDs are `75000d1f-XXXX-40f7-8204-ee627068ec88`.

| Code | Purpose |
|------|---------|
| `1001` | Main status, 20 bytes |
| `2001` / `2003` | Time sync. `2001` marks a classic, `2003` a Quell 2.0 |
| `4001` | Four-byte command word |

### Byte rotation

The serial number is on the unit. Reading it over Bluetooth (`2A25`) gives rotated bytes, and the spec
says how to undo that.

Take the last two digits of the serial number as a number `K`. Rotate byte
`i` left by `(K + i) mod 8` before a write, and right by the same amount after
a read. The time sync is not rotated.

With `K` = 42, the start word `6f f6 01 38` is sent as `bd b7 10 07`, and the
stop word `5d ae 00 95` as `75 75 00 b2`.

The spec lists all 15 command words in `protocol_details.commands`. It binds
none of them to a control, because the schema cannot apply the rotation.
`tests/test_neurometrix_quell_spec.py` checks the arithmetic.

See `device-specs/devices/neurometrix-quell.yaml` for the full
machine-readable spec.

## How sure are we?

- **From code, never tried**: the command words, the rotation, the status
  layout and the time sync. The examples prove the arithmetic only. No unit
  has been shown to accept them.
- **Probably**: the battery value is a percentage.
- **Unknown**: pairing, the units of every time, intensity and temperature
  field, and the history, settings, trace and update formats.
- The GATT properties are inferred from how the app uses each characteristic.

## References

- [Quell 2.0 user manual (PDF)](https://www.quellrelief.com/wp-content/uploads/2018/09/Quell-2.0-User-Manual-PN2204823-Rev-A.pdf)
- [Quell Series 6 user manual (PDF)](https://www.quellrelief.com/wp-content/uploads/2018/04/Quell-User-Manual-Series-6-04.05.2018.pdf)
- [Quell Series 5 user manual (PDF)](https://www.quellrelief.com/wp-content/uploads/2018/04/Quell-User-Manual-Series-5-04.05.2018.pdf)
