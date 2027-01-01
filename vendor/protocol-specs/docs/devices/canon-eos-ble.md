# Canon EOS and PowerShot cameras (Bluetooth)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Canon
> **Manufacturer Status**: Active

## Overview

Canon cameras with Bluetooth. A paired client can press the shutter and send a location. A second, simpler service copies the BR-E1 remote.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium |

1. Choose pairing with a smartphone in the camera's wireless menu.
2. Connect, bond and subscribe to 00010006-0000-1000-0000-d8492fffa821.
3. Write 01 and your name to 00010006, then 03 and a 16-byte ID, 04 and your name, and 05 02 to 0001000a.
4. Accept on the camera.
5. Write 01 to 0001000a to finish, then 02 to 00030010 for shooting mode.

Put the camera in its Bluetooth pairing menu. Then confirm on the camera.

## Pairing

Bond first, then do the app-level exchange above.

## Protocol Summary

All UUIDs end in `-0000-1000-0000-d8492fffa821`.

| Characteristic | Use |
|---|---|
| `00010006` | Name, and the answer to pairing |
| `0001000a` | Pairing details |
| `00030010` | Mode: 1 playback, 2 shooting, 3 wake, 4 end, 5 end and turn off, 6 force shooting |
| `00030030` | Shutter: `00 01` press, `00 02` release |
| `00040002` | Location: `01` turns it on, then a 20-byte message |
| `00050002`, `00050003` | Simple remote: pair, press |

For the simple remote, write `8c` to press the shutter, `4c` to focus and `0c` to release.

## How sure are we?

- **In the app and in furble:** the services, except the simple remote. The mode bytes and the pairing steps are in both too.
- **From furble only:** the simple remote service, the location message and the use of the shutter bytes.
- Cameras differ. Older ones only have the simple remote.

See `device-specs/devices/canon-eos-ble.yaml` for the full spec.
