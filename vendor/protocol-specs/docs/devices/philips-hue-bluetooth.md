# Philips Hue Lights (Bluetooth)

> **Status**: Spec Available
> **Protocol**: BLE
> **Manufacturer**: Signify (Philips Hue)
> **Manufacturer Status**: Active

## Overview

Hue bulbs, lamps and strips with the Bluetooth badge can be driven straight from
a phone or computer. No Hue Bridge, account or internet is needed. For lights
behind a bridge, see [Philips Hue Bridge](hue-bridge.md).

The facts come from the vendor's Hue Bluetooth app and three open clients. This
project has not tried them on a light.

Machine-readable spec: `device-specs/devices/philips-hue-bluetooth.yaml`. Where
this page and the spec disagree, the spec wins.

## Finding a light

Look for the advertised service `0xFE0F`, which is assigned to Signify. Common
names are "Hue Lamp", "Hue light" and "Hue ambiance lamp", but owners can change
them.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No, only bonding |
| Method | `ble_direct` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (open clients do it; not replayed) |

1. Switch the light off and on again. It takes a new bond only for a while after
   that.
2. Stay within a metre and connect.
3. Bond. There is no PIN. If the system asks for confirmation, accept.

If the control values refuse to be read, there is no bond. The light may still
belong to another phone or a voice assistant: reset it from there and try again.

## Controls

All are in service `932c32bd-0000-47a2-835a-a8d455b859dd`.

| Characteristic | Sets | Value |
|----------------|------|-------|
| `…0002` | Power | `00` off, `01` on |
| `…0003` | Brightness | 1 to 254 |
| `…0004` | Colour temperature | 153 to 500 mireds, little-endian |
| `…0005` | Colour | CIE x and y, each × 65535, little-endian |
| `…0007` | All of these, plus fades and effects | Type, length, value entries |

White-only lights have no `0004` or `0005`. Subscribe to `0007`: every report
carries the whole state.

## Not known yet

Schedules, gradients, firmware updates and the service data are not decoded. See
`remaining_unknowns` in the spec.

## References

- [HueBLE](https://github.com/flip-dots/HueBLE)
- [hue-ble-ctl](https://github.com/Mic92/hue-ble-ctl)
- [philble](https://github.com/npaun/philble)
