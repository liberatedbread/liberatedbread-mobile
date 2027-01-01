# Whistle pet trackers

> **Status**: Identify-only (untested)
> **Protocol**: BLE (first model: Bluetooth Classic)
> **Manufacturer**: Whistle Labs (Mars Petcare)
> **Manufacturer Status**: Shutdown

## Overview

Collar trackers whose server was switched off in 2025. A phone can still find one by its Bluetooth beacon. The data link is described, but its messages are not.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | low (not tried here) |

There is no way to set one up any more. It needed the vendor's server.

## Pairing

No bonding step was seen for the Bluetooth LE models.

## Protocol Summary

The tracker advertises `xxc8245c-829e-91b9-e34d-c7acb15a89d7`. The first byte is its state: `02`
means it has data to sync, `09` means the button was pressed.

It also sends an iBeacon. Its 16 bytes are the serial number (4 bytes), then
`ac c7 4d e3 b9 91 9e 82 5c 24 c8`, then the same state byte. That makes a lost tracker easy to
recognise.

## How sure are we?

- **Good:** the advertised UUIDs, the beacon and the two data links. They are plain in the app.
- **Maybe:** The second data link probably follows Ambiq's public sample.
- **Maybe:** The iPhone link of the first model is a guess from one number.
- **Not known:** The messages on the data link.
- **Not known:** Whether the tracker needs a key from the server.
- **Not known:** How to reset a tracker.

See `device-specs/devices/whistle-gps.yaml` for the full spec.
