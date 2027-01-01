# Jackery Explorer power stations

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Jackery
> **Manufacturer Status**: Active

## Overview

Portable power stations. Over Bluetooth a client can read the battery and the power going in and
out, and switch each group of outputs. All messages are JSON inside an encrypted frame.

!!! note "You need the unit's key"
    Jackery's server gives each station its own Bluetooth key. The owner can take it from the
    account once. After that no internet is needed.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The app handles a system pairing question if the station asks for one. Some models may do so.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000bdee-0000-1000-8000-00805f9b34fb` | Station | service |
| `0000ee01-0000-1000-8000-00805f9b34fb` | To the station | write without response |
| `0000ee02-0000-1000-8000-00805f9b34fb` | From the station | read, notify |

### Frame

`df ec 00`, command, kind, length, JSON, random byte, CRC-16. Newer models use a longer frame
that starts `df ed`. There are three ways to encrypt it, depending on the model. The YAML lists
them, with a worked frame.

See `device-specs/devices/jackery-power-station.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, the frames, the checksum and the three encryptions
- **Well supported**: the command numbers and the JSON keys they set
- **Maybe**: rb is probably the battery percentage; the other short keys in the answer are not all explained
- **Well supported**: which model number uses which encryption, from the app's model list
- **Unknown**: Units of most numbers in the answer.
- **Unknown**: Meaning of the numbers for the light and the screen.
- **Not tested**: none of this was run on a device by this project.

## References

- [Explorer 1000 Plus user manual](https://mm.jackery.com/content/dam/jackery/mm/user-guide/pps/Jackery%20Explorer%201000%20Plus%20User%20Manual.pdf)
