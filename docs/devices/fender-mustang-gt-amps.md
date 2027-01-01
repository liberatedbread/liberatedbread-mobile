# Fender Mustang GT, GTX and Rumble amplifiers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Fender
> **Manufacturer Status**: Active

## Overview

These amplifiers take protobuf messages over Bluetooth on services of Fender's own. We have the channels. We do not have the messages, so there is no control yet.

The Tone Master Pro is another product with its own protocol.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE and classic Bluetooth audio |
| Advertised service, GT family | `e8f1c844-9831-c1bc-6740-475a487b1082` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

No account or login was seen on the Bluetooth side.

1. Mustang GTX: press MENU, choose WIFI & BLUETOOTH, then BLUETOOTH, and turn it on.
2. Close the vendor app on every phone nearby.
3. Scan for the device and connect.
4. Turn on notifications.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

No pairing step was seen in the code we read. It may still happen on a real device.

## Protocol Summary

| Product | Service | From the amplifier (notify) | To the amplifier (write) |
|---|---|---|---|
| Mustang GT, GTX, Rumble | `82107b48-5a47-4067-bcc1-319844c8f1e8` | `1017adcc-dcbc-4387-a59f-2546b2ea5bb0` | `820a7e34-4e0a-4f90-8520-04ebce35a3a1` |
| Mustang LTX | `90559580-b707-11ee-acb1-7b7e30f12dcd` | `1017adcc-dcbc-4387-a59f-2546b2ea9ac3` | `820a7e34-4e0a-4f90-8520-04ebce352ea1` |
| Mustang Micro Plus | `90559580-b707-11ee-acb1-7b7e30f1af54` | `1017adcc-dcbc-4387-a59f-2546b2ea5bb0` | `820a7e34-4e0a-4f90-8520-04ebce35a3a1` |

The app sends protobuf messages over these channels. The GT family seems to advertise its service
number backwards, as `e8f1c844-9831-c1bc-6740-475a487b1082`.

The GAIA service `00001100-d102-11e1-9b23-00025b00a5a5` is for firmware updates only.

See `device-specs/devices/fender-mustang-gt-amps.yaml` for every field.

## How sure are we?

Well supported:

- The services and channels. They are in the compiled part of the app, with the model family next to them.

Maybes:

- Which byte order of the GT service number a real amplifier shows.
- That the Rumble amplifiers belong to the GT family.

Still unknown:

- The packets around the protobuf messages.
- The names in the scan.
- The layout of a sound preset.

## References

No public page about this protocol was found in the research.
