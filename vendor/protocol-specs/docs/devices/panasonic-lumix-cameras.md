# Panasonic LUMIX cameras

> **Status**: Spec available (untested)
> **Protocol**: WiFi + BLE
> **Manufacturer**: Panasonic
> **Manufacturer Status**: Active

## Overview

LUMIX cameras take simple web requests over Wi-Fi: start and stop a film, take a picture, focus, zoom, settings and live view. Newer ones also take the location and the time over Bluetooth, with no bond and no encryption.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Join the camera Wi-Fi, Bluetooth for time and location |
| Confidence | medium |

**Factory reset**: Not found in our sources.

## Pairing

Bluetooth on the S5 needs no bond. Anyone in range can write the time and location once Bluetooth is on. Wi-Fi is guarded by the network password and the access request.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `054ac620-3214-11e6-ac0d-0002a5d5c51b` | **Session** | |
| `8d08a420-3213-11e6-8aca-0002a5d5c51b` | Session start | write |
| `cd7a71a0-3213-11e6-8f56-0002a5d5c51b` | Client name | write |
| `1d74afe0-3214-11e6-8ab4-0002a5d5c51b` | **Location** | |
| `daff1bc0-3216-11e6-91c8-0002a5d5c51b` | Position | write |
| `37701b80-32a7-11e6-bb83-0002a5d5c51b` | Location ready | notify |
| `34738720-3214-11e6-b66b-0002a5d5c51b` | **Clock** | |
| `ead55e60-3216-11e6-a42e-0002a5d5c51b` | Time | write |
| `4cf487c0-32a7-11e6-a50d-0002a5d5c51b` | Clock ready | notify |
| `5ae57260-3214-11e6-979e-0002a5d5c51b` | **Unknown service A** | |
| `0d6f1880-3217-11e6-a4cb-0002a5d5c51b` | Unknown | write |
| `18345be1-3217-11e6-b56c-0002a5d5c51b` | Unknown signal | notify |
| `6b005f20-3214-11e6-a5ac-0002a5d5c51b` | **Unknown service B** | |
| `7be5faae-475b-11e7-a919-92ebcb67fe33` | **Remote shutter** | |
| `7be5fd56-475b-11e7-a919-92ebcb67fe33` | Remote command | write |
| `7be5fe6e-475b-11e7-a919-92ebcb67fe33` | Remote answer | notify |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `start_session` | `4d 45 49 30 01 00 10 00 80 01 02 00 00 03 0b 54` | Start a session. Send this first. |
| `remote_check`, `remote_start`, `remote_finish` | `01`, `02`, `03` | Start and end the remote shutter. |
| `remote_shutter_press`, `remote_shutter_release` | `04`, `05` | Shutter button. |
| `remote_record_press`, `remote_record_release` | `06`, `07` | Film button. |
| `set_location` | `{gps_seconds} {latitude} {longitude} {altitude} 41 00` | Send one position. |

Over Wi-Fi every request is a GET on `/cam.cgi`, port 80, with a `mode` value. The answer is short XML.

The full machine-readable spec is `device-specs/devices/panasonic-lumix-cameras.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The Wi-Fi requests, from three independent clients.
- Bluetooth time and location on the S5.

**Maybes**:

- That other models use the same Bluetooth services.
- The service UUID as a scan filter.

**Not known**:

- How the two check bytes of the session start are made.
- How to start the camera Wi-Fi over Bluetooth.
- The layout of the live view packets beyond a JPEG picture in each.

## References

- [lux-lat-long-log](https://github.com/tobiasbrummer/lux-lat-long-log)
- [lumixproto](https://github.com/cleverfox/lumixproto)
- [python_lumix_control](https://github.com/palmdalian/python_lumix_control)
- [LumixCameraAscomDriver](https://github.com/totoantibes/LumixCameraAscomDriver)
- [lumix-wifi-webcam](https://github.com/michaeltandy/lumix-wifi-webcam)
- [DC-S5M2 manual](https://help.na.panasonic.com/wp-content/uploads/2023/02/DCS5M2_DVQP2839ZA_ENG.pdf)
