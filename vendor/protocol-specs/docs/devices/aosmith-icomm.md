# A. O. Smith iCOMM water heaters

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: A. O. Smith
> **Manufacturer Status**: Active

## Overview

Water heaters with built-in Wi-Fi and Bluetooth, mostly heat pumps. Over Bluetooth a client can
read the state, set the temperature and choose the mode, with no internet.

Hot water can scald. Keep the set temperature at or below 49 C (120 F) unless there is a mixing
valve.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| PIN | Part of the advertised name |
| Before you start | Press the Bluetooth button on the panel |
| Confidence | low (not tried by this project) |

Press the Bluetooth button, connect, write the PIN as text, pair, and then start a session. The
session needs a pair key of 18 bytes. The app takes it from the cloud account. We do not know if
the heater accepts any other.

## Pairing

The heater must be in pairing mode for the first connection.

## Protocol Summary

Write to `69400003-b5a3-f393-e0a9-e50e24dcca99` and listen on
`69400002-b5a3-f393-e0a9-e50e24dcca99`. Every frame ends with a CRC-8/MAXIM byte.

| Task | Frame |
|---|---|
| Read the state | `bd a0 07 1a 00 03 3a` |
| Set 120 F | `bd 40 08 1a 01 00 78 42` |
| Hybrid mode | `bd 40 08 1a 00 00 10 4e` |

An answer has five header bytes and then 16 bit values, high byte first.

See `device-specs/devices/aosmith-icomm.yaml` for the full spec.

## How sure are we?

The frames, blocks and modes come from the maker's app. The session start is less sure: the steps
are clear, but we do not know which pair keys a heater accepts. The newest heat pumps use
block `0b` instead, with the temperature in Celsius times 256 and other mode numbers. The fixed
commands here are for the older block. No heater was tried.

## References

- [py-aosmith](https://github.com/bdr99/py-aosmith)
- [aosmith-water-heater](https://github.com/ericboehs/aosmith-water-heater)
