# Leica DISTO D1 / D110 Laser Distance Meters

> **Status**: Spec Available
> **Protocol**: BLE
> **Manufacturer**: Leica Geosystems
> **Manufacturer Status**: Active

## Overview

Press the button on the meter and the distance arrives over Bluetooth. A client can
also switch the laser on and take a reading. The facts come from one open client.
This project has not tried them on a meter.

Other DISTO models share the name but may use Bluetooth Classic or an encrypted
link. They are not covered.

Machine-readable spec: `device-specs/devices/leica-disto-d1.yaml`. Where this page
and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (an open client does it; not replayed) |

1. Turn on Bluetooth on the meter.
2. Look for a name starting `DISTO` and connect.
3. Check for service `3ab10100-f831-4395-b29d-570977d5bf94`. Without it, this is
   another model.
4. Wait 950 ms, subscribe to the distance, wait 100 ms, subscribe to the unit.

## Characteristics

| Characteristic | Carries | Value |
|----------------|---------|-------|
| `3ab10101-…` | Distance | Little-endian float |
| `3ab10102-…` | Unit | 0 m, 1 ft, 2 in, 3 to 5 mm, 6 yd, 7 to 9 ft+in |
| `3ab10109-…` | Commands | ASCII: `g` measure, `o` laser on, `p` laser off |

`gi` and `iv` ask for an angle. Where the answer arrives is not recorded.

!!! warning "Check the unit before relying on a reading"
    The open client shows the number beside the unit as it arrives. Nobody has
    recorded whether the number itself changes with the unit or is always in
    metres.

## References

- [leica-disto-transfer](https://github.com/FablabPPR/leica-disto-transfer)
- [ImageMeter's device table](https://www.imagemeter.com/manual/bluetooth/devices/)
