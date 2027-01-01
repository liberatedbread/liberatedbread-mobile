# LINAK HOMELINE beds and recliners

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: LINAK
> **Manufacturer Status**: Active

## Overview

Motors and control boxes from LINAK in beds and recliners. Many bed brands use them. The Bluetooth service is the
same as on LINAK desks, but the codes for the parts differ.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset**: No reset steps were found.

## Pairing

Pairing required: Yes. Security mode: `unknown`. The bed or adapter accepts a new phone for 3 minutes after power comes on. While the app is connected, the Bluetooth hand control does not work.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `99fa0001-338a-1024-8a49-009c0215f78a` | Control | service |
| `99fa0002-338a-1024-8a49-009c0215f78a` | Command | write, write without response |
| `99fa0003-338a-1024-8a49-009c0215f78a` | Error | read, notify |
| `99fa0020-338a-1024-8a49-009c0215f78a` | Position | service |
| `99fa0025-338a-1024-8a49-009c0215f78a` | Feet position | read, notify |
| `99fa0026-338a-1024-8a49-009c0215f78a` | Head position | read, notify |
| `99fa0027-338a-1024-8a49-009c0215f78a` | Legs position | read, notify |
| `99fa0028-338a-1024-8a49-009c0215f78a` | Back position | read, notify |
| `99fa0029-338a-1024-8a49-009c0215f78a` | Mask | read |
| `99fa0061-338a-1024-8a49-009c0215f78a` | Battery | read, notify |

### Moving a part

Send `0b 00` for back up and repeat it while the back should go on. Send `ff 00` to stop. Watch the bed while it
moves.

To pair, take the mains plug out and put it in again. The bed accepts a new phone for 3 minutes.

See `device-specs/devices/linak-bed-control.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the services and the command codes
- **Well supported**: two bytes for each command
- **Well supported**: the pairing window
- **Maybe**: the unit of the position, which is probably centimetres of actuator travel
- **Unknown**: Advertised names.
- **Unknown**: The maker data.
- **Unknown**: The unit of the position.
- **Not tested**: none of this was run on a device by this project.

## References

- [Bed Control app manual](https://cdn.linak.com/-/media/files/user-manual-source/en/homeline-bed-control-app-user-manual-eng.pdf)
