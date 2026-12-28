# OWON Bluetooth Multimeters

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: OWON
> **Manufacturer Status**: Active

## Overview

Handheld multimeters that send every reading over Bluetooth: the B35 and B41T families,
the CM2100B clamp meter and the OW18E. Only models sold with Bluetooth do this, and B35
meters made before the middle of 2017 use a different format that is not covered.

The B35 family can also be controlled: range, hold, backlight and the other buttons.

**Do not use a reading on a phone to decide that a circuit is safe to touch.** The phone
may be showing an old reading.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `BDM` |
| Confidence | medium (from open-source clients and the manual, not tried) |

Hold the button with the Bluetooth symbol until the symbol appears on the display, then
connect. Bluetooth switches itself off after 10 idle minutes on the 35 and B41T series.

## Pairing

None. Only one client can connect at a time.

## Protocol Summary

Service `fff0`. Subscribe to `fff4` for a 6-byte reading about every 0.6 seconds. Numbers
are low byte first.

| Bytes | Bits | Meaning |
|---|---|---|
| 0–1 | 6–9 | Function: 0 DC V, 1 AC V, 2 DC A, 3 AC A, 4 Ω, 5 F, 6 Hz, 7 %, 8 °C, 9 °F, 10 diode, 11 continuity, 12 hFE, 13 non-contact voltage |
| 0–1 | 3–5 | Prefix: 1 nano, 2 micro, 3 milli, 4 none, 5 kilo, 6 mega |
| 0–1 | 0–2 | Digits after the decimal point; 7 means over range |
| 2 | | Flags: 1 hold, 2 relative, 4 auto range, 8 low battery, 16 minimum, 32 maximum |
| 4–5 | 0–14 | The digits |
| 4–5 | 15 | Set when negative |

`33 f1 04 00 58 04` is 1.112 MΩ on auto range.

The decimal point moves from one reading to the next, which the spec format cannot apply
by itself. A client that only shows the fields will show the digits, decimal places and
prefix separately.

Buttons are two bytes written to `fff3`, for example `03 00` for the backlight. Recordings
stored in the meter use `fff1`.

See `device-specs/devices/owon-bluetooth-multimeter.yaml` for the full spec.

## References

- [owonb35](https://github.com/DeanCording/owonb35)
- [Owon-Multimeters](https://github.com/sercona/Owon-Multimeters)
