# Geberit AquaClean Shower Toilets

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Geberit
> **Manufacturer Status**: Active

## Overview

Shower toilets: Mera Comfort, Mera Classic, Sela, Tuma and Cama. Bluetooth starts and stops
the shower, dryer, lid and odour extraction, and reports what is running. Only the Mera
Comfort was measured. The AquaClean Alba uses another, encrypted protocol.

> **Warning:** warm water, hot air and a moving lid. Start nothing unless you are the person
> sitting there, and keep it out of automations.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

Look for a name starting with `Geberit` and the advertised service `3ea0`. The toilet takes one
client at a time and its remote control stops working meanwhile, so disconnect when done.

## Pairing

None on these models.

## Protocol Summary

Frames are 20 bytes. Requests go to `3334429d-90f3-4c41-a02d-5cb3a13e0000` and the next three
characteristics; replies come from the four after that, and each must be acknowledged.

`11 04 ff 00 05 e7 e7 01 01 09 01 03`, filled with zeros, stops the shower and dryer. All other
controls toggle, so read the state first.

| State | Meaning |
|---|---|
| 0 | Someone is seated |
| 1, 2, 3 | Rear shower, lady shower, dryer running |
| 4, 5 | Descaling, and minutes left |
| 6 | Last error |

Never ask for more than eight states at once: that stops filter readings until the toilet is
unplugged. Descaling, lid calibration and filter reset are left out.

See `device-specs/devices/geberit-aquaclean.yaml` for the full spec.

## References

- [homey-geberit-aquaclean](https://github.com/torp93/homey-geberit-aquaclean)
- [geberit-aquaclean](https://github.com/jens62/geberit-aquaclean)
- [Mera Comfort manual](https://cdn.data.geberit.com/documents/966.732.00.0_06.pdf)
