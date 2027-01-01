# Blackstar BEAM amplifiers

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Blackstar Amplification
> **Manufacturer Status**: Active

## Overview

Guitar amplifiers that are set up from the BEAM app. Control uses standard Bluetooth MIDI. Music
uses a second, Bluetooth Classic connection.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Control connection | `BEAM MINI BLE` or `BEAM SOLO BLE` |
| Music connection | `BEAM MINI Audio` or `BEAM SOLO Audio` |
| Confidence | medium (not tried by this project) |

Connect to the control name in the app and accept the pairing request. Do this first: an amp that
is paired for music may not show up in the app. For music, press the Bluetooth button once and pair
the music name in the phone settings.

## Pairing

Accept the request. No code is mentioned.

## Protocol Summary

Service `03b80e5a-ede8-4b33-a751-6ce34ec4c700` and characteristic
`7772e5db-3868-4112-a1a9-f2669d106bf3`, the standard pair for Bluetooth MIDI. The vendor messages
inside are not mapped.

See `device-specs/devices/blackstar-beam.yaml` for the full spec.

## How sure are we?

The MIDI service and the names are solid. The messages are known only by purpose, not by their
bytes, so this page cannot control an amp.

## References

- [BEAM app connection help](https://blackstaramps.com/beam-app-connection-help/)
- [outsider, for older ID amps over USB](https://github.com/jonathanunderwood/outsider)
