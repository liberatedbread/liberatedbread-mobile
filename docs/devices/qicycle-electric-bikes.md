# QiCYCLE electric bikes and iRiding sensors

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: iRiding
> **Manufacturer Status**: Active

## Overview

Folding and city bikes with a motor, sold under the Xiaomi QiCYCLE name. The C2 sends its battery level. The T2 needs a short handshake, and then also takes the support level and the lights.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `aa210001-2a75-43c8-9d6f-d757468c80e9` | **QiCYCLE bike** | |
| `aa210002-2a75-43c8-9d6f-d757468c80e9` | Login (T2) | write, indicate |
| `aa210003-2a75-43c8-9d6f-d757468c80e9` | Firmware files | write, indicate |
| `aa210004-2a75-43c8-9d6f-d757468c80e9` | Commands and status | write, notify |

Frames end with a CRC-16 and are packed with SLIP. The C2 talks at once. The T2
first wants a handshake: it sends 8 random bytes and takes their MD5 back.

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `t2_handshake_start` | `00 00 01 a0 02 1b c0` | T2: start the handshake. Write it to the login characteristic. |
| `t2_version` | `00 00 01 a2 22 59 c0` | T2: ask for the Bluetooth version. Last step of the handshake. Write it to the login characteristic. |
| `t2_status` | `00 00 01 8d f7 d4 c0` | T2: read all settings and the battery. See T2Settings. |
| `t2_serials` | `00 00 01 22 b3 d1 c0` | T2: ask for the part serials and versions. Private to the owner. |
| `t2_assist_0` | `00 00 02 30 00 7a f9 c0` | T2: support level 0. No help from the motor. **Advanced.** |
| `t2_assist_1` | `00 00 02 30 01 6a d8 c0` | T2: support level 1. **Advanced.** |
| `t2_assist_2` | `00 00 02 30 02 5a bb c0` | T2: support level 2. **Advanced.** |
| `t2_assist_3` | `00 00 02 30 03 4a 9a c0` | T2: support level 3. **Advanced.** |
| `t2_light_auto` | `00 00 02 80 01 74 d5 c0` | T2: lights on automatic. |
| `t2_light_on` | `00 00 02 80 02 44 b6 c0` | T2: lights on. |
| `t2_light_off` | `00 00 02 80 03 54 97 c0` | T2: lights off. |
| `t2_unit_km` | `00 00 02 81 01 47 e4 c0` | T2: show km. |
| `t2_unit_miles` | `00 00 02 81 00 57 c5 c0` | T2: show miles. |
| `t2_factory_reset` | `00 00 02 88 01 fd 7c c0` | T2: restore factory settings. **Advanced.** Finish the handshake first; only while the bike stands still. |
| `c2_serials` | `00 22 19 2f c0` | C2: ask for the part serials and versions. Private to the owner. |
| `c2_unit_km` | `00 81 01 f4 14 c0` | C2: show km. |
| `c2_unit_miles` | `00 81 00 e4 35 c0` | C2: show miles. |
| `c2_rides` | `00 83 00 01 f6 eb c0` | C2: ask if there are stored rides. The answer is 01 83 00 01 for yes and 01 83 00 00 for no. |

`t2_factory_reset` restores the bike's factory settings; it is marked advanced,
needs the handshake first, and must only be sent while the bike stands still.

The T2 can also open and close its handlebar lock (command `0x3a`) and battery
lock (command `0x3b`). The command channel's only gate is a keyless handshake
(an MD5 of the bike's challenge, no secret), so anyone in range could work the
locks; the exact unlock bytes are therefore described by role only, not spelled
out. Never send a lock command to a moving bike. A separate one-click unlock
(`0x50`/`0x51`) carries AES-encrypted bytes under a key the app derives, so that
path needs the key. A reset that only rewrites recorded usage is out of scope.

The full machine-readable spec is `device-specs/devices/qicycle-electric-bikes.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The service numbers, scan names, frames, handshake and status layouts, as written in the app.

**Maybes**:

- That the range is in km.
- That other models use the C2 frames.

**Not known**:

- The scale of the T2 speed and charge time.
- How to change anything but the units on a C2.
- Whether the bike needs a bond.

## References

- Our own reading of the vendor app. No public source is known.
