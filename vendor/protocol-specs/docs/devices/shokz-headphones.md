# Shokz OpenRun Pro 2 and OpenSwim Pro

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (RFCOMM)
> **Manufacturer**: Shokz
> **Manufacturer Status**: Active

## Overview

Bone-conduction headphones. Sound uses the normal Bluetooth audio profiles. A separate
RFCOMM channel gives the battery level, equalizer, language and two-device settings.
Other Shokz models are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, ordinary pairing |
| Method | `bt_classic_pairing` |
| Confidence | medium (from Gadgetbridge, not tried) |

Pair them as headphones, then open RFCOMM to `0000fef0-0000-1000-8000-00805f9b34fb`. The host
may not list that UUID among the services. No account is needed.

## Pairing

Needed. The names are exactly `OpenRun Pro 2 by Shokz` and `OpenSwim Pro by Shokz`. An
independent iPhone app cannot use the control channel, because iOS does not offer RFCOMM.

## Protocol Summary

Frames start `a5 5a` and numbers are low byte first. Each has a group (1 set, 2 get, 3 event),
a code, some data, and a CRC-16/MAXIM of everything from byte 12. A reply is the same code
with `0x8000` added. Send one command at a time.

| Function | Group / code |
|---|---|
| Firmware version | 2 / `0x02` |
| Battery, (value + 1) × 10 % | 2 / `0x03` |
| Read, set equalizer | 2 / `0x08`, 1 / `0x0e` |
| Read, set language | 2 / `0x06`, 1 / `0x02` |
| Read, set MP3 or Bluetooth (OpenSwim Pro) | 2 / `0x1c`, 1 / `0x25` |

See `device-specs/devices/shokz-headphones.yaml` for the full spec.
