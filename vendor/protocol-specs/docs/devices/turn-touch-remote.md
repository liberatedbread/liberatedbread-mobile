# Turn Touch remote

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Turn Touch
> **Manufacturer Status**: Active

## Overview

Turn Touch is a wooden remote with four buttons. Each press arrives as two bytes over
Bluetooth. No account is needed, and the maker's own app is open source.

Machine-readable spec: `device-specs/devices/turn-touch-remote.yaml`. Where this page
and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | medium |

1. Press a button to wake the remote.
2. Connect and subscribe to 99c31525.
3. Press each of the four buttons.

## Button events

| Button | Press | Double press | Hold |
|--------|-------|--------------|------|
| North | `fe 00` | `ef 00` | `fe ff` |
| East | `fd 00` | `df 00` | `fd ff` |
| West | `fb 00` | `bf 00` | `fb ff` |
| South | `f7 00` | `7f 00` | `f7 ff` |

`ff 00` means that all buttons are released.

## How sure are we?

- **Well supported:** the UUIDs and the button bytes. The maker's app and an independent client agree.
- **From the firmware source:** a name may be up to 32 bytes, and no bond is needed. In scans the
  remote shows the short service number 1523, not the full service UUID, so scan by name.
- **Not known:** whether every remote sold runs the published firmware.

## References

- [turntouch-android](https://github.com/samuelclay/turntouch-android): The maker's open
  Android app.
- [turntouch-remote](https://github.com/samuelclay/turntouch-remote): The maker's
  firmware and board files.
- [python-turntouch](https://github.com/antsar/python-turntouch): Independent Python
  client.
