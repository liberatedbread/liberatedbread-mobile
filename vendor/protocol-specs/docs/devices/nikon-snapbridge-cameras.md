# Nikon SnapBridge cameras

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Nikon
> **Manufacturer Status**: Active

## Overview

Nikon cameras with SnapBridge keep a Bluetooth link to the phone for time, place, remote shutter and for switching on Wi-Fi. Pictures go over Wi-Fi with PTP/IP. The link starts with a four-step login whose maths is in a native library and was not decoded here. Open-source projects have solved it.

## Hardware

| Property | Value |
|----------|-------|
| Models | Nikon Z, D-SLR and COOLPIX cameras with SnapBridge |
| Radio | Bluetooth LE, on some models Classic, and Wi-Fi |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Pair from the camera menu |
| Confidence | medium |

**Factory reset**: Not found in our sources.

## Pairing

Login packets are 17 bytes: a step number from 1 to 4, eight random bytes and an eight-byte device number. Client and camera take turns. How steps 3 and 4 are worked out is in the native library.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000de00-3dd4-4255-8d62-6dc7b9bd5561` | **SnapBridge** | |
| `00002000-3dd4-4255-8d62-6dc7b9bd5561` | Login | read, write, notify |
| `00002001-3dd4-4255-8d62-6dc7b9bd5561` | Power | read, write |
| `00002002-3dd4-4255-8d62-6dc7b9bd5561` | Client name | write |
| `00002003-3dd4-4255-8d62-6dc7b9bd5561` | Camera name | read |
| `00002004-3dd4-4255-8d62-6dc7b9bd5561` | Wi-Fi and Classic settings | read |
| `00002005-3dd4-4255-8d62-6dc7b9bd5561` | Start a fast link | read, write |
| `00002006-3dd4-4255-8d62-6dc7b9bd5561` | Clock | read, write |
| `00002007-3dd4-4255-8d62-6dc7b9bd5561` | Location | read, write |
| `00002008-3dd4-4255-8d62-6dc7b9bd5561` | What the camera wants | read, notify |
| `00002009-3dd4-4255-8d62-6dc7b9bd5561` | Features | read |
| `0000200a-3dd4-4255-8d62-6dc7b9bd5561` | Cable connected | read, notify |
| `0000200b-3dd4-4255-8d62-6dc7b9bd5561` | Serial number | read |
| `00002a19-3dd4-4255-8d62-6dc7b9bd5561` | Battery level | read, notify |
| `00002020-3dd4-4255-8d62-6dc7b9bd5561` | Remote control status | read, notify |
| `00002021-3dd4-4255-8d62-6dc7b9bd5561` | Remote control | write, notify |
| `00002080-3dd4-4255-8d62-6dc7b9bd5561` | Category | read |
| `00002081-3dd4-4255-8d62-6dc7b9bd5561` | Why it cannot shoot | read, notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `start_wifi` | `01` | Ask the camera to start its Wi-Fi network. |
| `start_classic` | `02` | Ask the camera to start Classic Bluetooth. |
| `get_features` | `04 00 01 00` | Ask what the remote control can do. |
| `remote_control_on` | `05 00 11 00 01` | Enter remote control mode. |
| `remote_control_off` | `05 00 11 00 00` | Leave remote control mode. |
| `shutter` | `06 00 12 00 03 {state}` | Press or release the shutter button. |
| `shutter_half` | `06 00 12 00 02 {state}` | Press or release the shutter button half-way. |
| `movie_record` | `06 00 12 00 04 {state}` | Press or release the movie button. |
| `playback_key` | `06 00 12 00 06 {state}` | Press or release the playback button. |
| `menu_key` | `06 00 12 00 05 {state}` | Press or release the menu button. |
| `power_key` | `06 00 12 00 01 {state}` | Press or release the power button. **Advanced.** |
| `press_key` | `06 00 12 00 {key} {state}` | Press or release any button by number. **Advanced.** |
| `get_shooting_info` | `04 00 13 00` | Ask for shooting information. |

All UUIDs use the base `0000xxxx-3dd4-4255-8d62-6dc7b9bd5561`. A shutter press is `06 00 12 00 03 01` and the release `06 00 12 00 03 00`. Turn on remote control mode first with `05 00 11 00 01`.

The full machine-readable spec is `device-specs/devices/nikon-snapbridge-cameras.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The UUID table and the layouts for time, location, battery and remote control.
- The service is in the advertisement. The app filters on it.

**Maybes**:

- The remote control requests probably need a newer camera. Check the features value first.
- PTP/IP on port 15740.

**Not known**:

- The login maths.
- The key for the Wi-Fi settings.

## References

- [furble](https://github.com/gkoh/furble)
- [nsg](https://github.com/hurui200320/nsg)
- [aero-shutter](https://github.com/subhashraveendran/aero-shutter)
- [SnapBridge guide for COOLPIX (PDF)](https://download.nikonimglib.com/archive3/nRIfo00wseJT032HpCS88wWkM226/SnapBridgeCG_CPX_v25_(En)04.pdf)
