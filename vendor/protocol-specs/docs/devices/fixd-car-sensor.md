# FIXD car sensor

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: FIXD
> **Manufacturer Status**: Active

## Overview

FIXD plugs into the diagnostic port of a car and talks Bluetooth. It takes the text commands of ELM327 car adapters, each ending in a carriage return. There are two layouts: most models use the service `fff0`, and one model named `FIXD` uses `18f0`. Look for both after connecting.

Never send `ATUPGRADE`, `ATPROMODE` or `ATAPPERA`. They belong to the firmware update and erase the program of the adapter.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE |
| Bluetooth name | `FIXD`, `FIXD2`, `Appraisal PRO`, `Auto Assist` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

No account or login was seen on the Bluetooth side.

1. Plug the sensor into the diagnostic port and turn on the ignition.
2. Close the vendor app on every phone nearby.
3. Scan for the device and connect.
4. Turn on notifications.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

No pairing step was seen in the code we read. It may still happen on a real device.

## Protocol Summary

| Service | Characteristic | Access | Role |
|---|---|---|---|
| Serial link `0000fff0-0000-1000-8000-00805f9b34fb` | `0000fff1-0000-1000-8000-00805f9b34fb` | read, notify | From the sensor |
| Serial link `0000fff0-0000-1000-8000-00805f9b34fb` | `0000fff2-0000-1000-8000-00805f9b34fb` | write | To the sensor |
| Second layout `000018f0-0000-1000-8000-00805f9b34fb` | `00002af0-0000-1000-8000-00805f9b34fb` | read, notify | From the sensor |
| Second layout `000018f0-0000-1000-8000-00805f9b34fb` | `00002af1-0000-1000-8000-00805f9b34fb` | write | To the sensor |

| UUID | Name |
|---|---|
| `0000fff1-0000-1000-8000-00805f9b34fb` | From the sensor |
| `0000fff2-0000-1000-8000-00805f9b34fb` | To the sensor |
| `00002af0-0000-1000-8000-00805f9b34fb` | From the sensor, second layout |
| `00002af1-0000-1000-8000-00805f9b34fb` | To the sensor, second layout |

See `device-specs/devices/fixd-car-sensor.yaml` for every field.

## How sure are we?

Well supported:

- The names, both layouts and the text commands. They are in the app.

Maybes:

- That `fff1` sends notifications.
- If Auto Assist needs a login.

Still unknown:

- The end of each answer. Probably the `>` prompt of ELM327 adapters.

## References

No public page about this protocol was found in the research.
