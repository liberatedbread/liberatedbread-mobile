# Kwikset Halo and Aura smart locks

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Kwikset
> **Manufacturer Status**: Active

## Overview

Door locks with Bluetooth, and on the Halo also Wi-Fi. The Bluetooth messages are encrypted with keys
that the maker's cloud gives to the owner's account. So this page mostly helps to recognise the lock
and to read its state if the lock allows that.

Aura Reach and Halo Select also speak Matter. Use that for local control.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | low |

**Factory reset** (not tried here):

1. Take the batteries out.
2. Press and hold the programming button.
3. Put the batteries in while you hold it, and hold for 30 seconds.
4. Follow the last step for your model in its guide.

Deletes all codes, schedules and Wi-Fi settings and resets the lock settings. Other models may differ, so follow their guide.

## Pairing

Pairing required: Unknown. Security mode: `unknown`. The app keeps a list of bonded phones on the lock, so bonding is likely. It then opens an encrypted channel.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `4d050010-766c-42c4-8944-42bc98fc2d09` | Lock | service |
| `4d050011-766c-42c4-8944-42bc98fc2d09` | Information | read |
| `4d050012-766c-42c4-8944-42bc98fc2d09` | State | read, notify |
| `4d050013-766c-42c4-8944-42bc98fc2d09` | Settings | read |
| `4d050014-766c-42c4-8944-42bc98fc2d09` | Access codes | read |
| `4d050015-766c-42c4-8944-42bc98fc2d09` | Event log | read |
| `4d050017-766c-42c4-8944-42bc98fc2d09` | To the lock | write |
| `4d050018-766c-42c4-8944-42bc98fc2d09` | Connection | read |
| `4d050019-766c-42c4-8944-42bc98fc2d09` | From the lock | notify |
| `4d050080-766c-42c4-8944-42bc98fc2d09` | First set-up | service |
| `4d050090-766c-42c4-8944-42bc98fc2d09` | Bluetooth | service |
| `4d0500a0-766c-42c4-8944-42bc98fc2d09` | Update | service |

The lock is best found by its manufacturer data. It holds `56 03`, at the start on an Aura Reach and after a 9-byte serial number on the others. The byte after the first 11 gives the model.

See `device-specs/devices/kwikset-halo-aura.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the services
- **Well supported**: the order of the first state bytes
- **Well supported**: the command numbers
- **Maybe**: whether the state can be read without the vendor's keys
- **Well supported**: battery percent at byte 12
- **Maybe**: which model has which service
- **Unknown**: Advertised name.
- **Unknown**: The key exchange in detail.
- **Not tested**: none of this was run on a device by this project.

## References

- [Aura Reach installation guide](https://fccid.co/api/files/s2/fccids/NUL-AURA2/files/cadb853c_Users_Manual.pdf)
- [Halo Touch (959) installation guide](https://kwiksetprodstorage.blob.core.windows.net/documents/kw_ig_5066856_959_eng_.pdf)
