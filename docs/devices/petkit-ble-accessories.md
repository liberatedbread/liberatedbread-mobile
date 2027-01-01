# PETKIT Bluetooth Accessories

> **Status**: Spec Available (untested)
> **Protocol**: BLE (framed commands with an app-layer login)
> **Manufacturer**: PETKIT
> **Manufacturer Status**: Active

## Overview

An odour spray (K3), a fish tank (AQ, AQ1S, AQR), an aquarium heater (R2, AQH1), a dryer box (HG) and a pet tag (P3). They share the frame and login of the [Eversweet fountains](petkit-eversweet.md).

!!! warning "The aquarium heater and the dryer box make heat around live animals"
    A heater that runs dry can break or start a fire. A wrong target can kill fish or hurt a pet in the dryer. Nothing here was tried on a device. Keep the maker's own limits and alarms in use.

## Hardware

| Property | Value |
|----------|-------|
| Radio | Bluetooth LE |
| Advertised names | `Petkit_K3`, `Petkit_AQ…`, `Petkit_R2`, `Petkit_HG…`, `Petkit_P3…` |
| Characteristics | `aaa2` write, `aaa1` notify |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

1. Connect and subscribe to aaa1.
2. Send get_device_id. Keep the eight-byte ID.
3. Send command 86 with the eight-byte secret, or zeros when the ID is zero. Expect: one byte, 01.
4. Send command 84 with the time. See petkit-eversweet.
5. Send get_state and get_settings.

**Factory reset**: No reset steps were found for these models.

## Pairing

No Bluetooth pairing. Each connection needs the eight-byte secret, which goes over the air in the clear.

## Protocol Summary

| Command | Purpose |
|---|---|
| 210 | Read state |
| 211 | Read settings |
| 212 | Limits, or history |
| 220 | On, off or another action |
| 221 | Write settings |
| 230 | State push from the device |

Every product has its own table for the same command. Turning on the heater or the dryer is marked advanced.

See `device-specs/devices/petkit-ble-accessories.yaml` for every field.

## How sure are we?

Medium for the frame, which open clients confirm on the fountains. Lower for the tables, which come from one read of the app. The dryer's temperature scale and several time units are not known, so they stay raw.

Still unknown:

- Units of the times on the heater and the dryer.
- Dryer temperature scale.
- K3 action codes.
- Reset steps.

## References

- [aavdberg/ha-petkit](https://github.com/aavdberg/ha-petkit)
