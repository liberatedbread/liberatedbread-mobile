# Keurig Eccellenza with Remote Brew

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Keurig Dr Pepper
> **Manufacturer Status**: Active

## Overview

Office coffee machines with an extra Bluetooth kit. A client can follow the state, read the drink
list and start a drink.

Every machine has its own service number. It is in the QR code on the machine. In the YAML file the
characteristics sit under a placeholder service for that reason. Look them up by their own numbers.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. No pairing step was found in the app.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `00000000-0000-0000-0000-000000000000` | The machine's own service | service |
| `39426f07-786f-4a0b-88b4-613f2c3770cc` | Machine state | read, notify |
| `ff55be3a-a7dc-4e66-a8d2-605666e50155` | Command | write |
| `dec03840-8e36-11ea-bc55-0242ac130003` | Drink list | notify |
| `a62ff736-e63d-11ea-adc1-0242ac120002` | Texts | notify |
| `d03a6c37-c0dd-45cc-acb5-aa5297e3819e` | Machine settings | read |
| `3ed5de52-8e36-11ea-bc55-0242ac130003` | Language | read, write |

### Brewing

`01 03` picks drink 3, `02 01` a medium cup, `03 02` strong, and `05` brews. The app sends these only
while the machine is ready (state 4). Put a cup under the spout first.

See `device-specs/devices/keurig-remote-brew.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the characteristics, the command codes and the state list
- **Maybe**: how many bytes the state has
- **Maybe**: the meaning of some menu fields
- **Maybe**: what the bytes of the machine settings mean
- **Unknown**: The machine settings.
- **Unknown**: The form of the QR code beyond the service number.
- **Not tested**: none of this was run on a device by this project.

## References

- [Eccellenza Touch product page](https://commercial.keurig.com/brewers/keurig-collection-eccellenza-touch/)
