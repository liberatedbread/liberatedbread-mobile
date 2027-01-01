# Logi Circle and Circle 2 cameras

> **Status**: Spec Available (untested)
> **Protocol**: BLE (setup) / HomeKit
> **Manufacturer**: Logitech
> **Manufacturer Status**: Active

## Overview

Wi-Fi cameras that are set up over Bluetooth. This page gives the full setup channel, so a camera
can be put on a network without the vendor app. Live video goes through the maker's cloud. A
wired Circle 2 can also be used through Apple Home.

!!! warning "Open while in setup mode"
    The setup channel has no login. Older cameras take the Wi-Fi password as plain text.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium |

**Factory reset** (not tried here):

- **Circle 2:** hold the button on the side for 9 seconds, until the ring blinks magenta and green.
- **First Circle:** press a paper clip into the hole in the back of the base. Wait for a
  beep, then hold for another 6 seconds, until two beeps.

This puts the camera back in setup mode.

## Pairing

Pairing required: No. Security mode: `none`. No bond and no login. In setup mode anyone in range can send these messages.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `00000a00-4242-2db2-9c5d-4b525950544f` | Setup | service |
| `00000a02-4242-2db2-9c5d-4b525950544f` | Version | read |
| `00000a03-4242-2db2-9c5d-4b525950544f` | Piece size | write |
| `00000a05-4242-2db2-9c5d-4b525950544f` | Requests | write |
| `00000a06-4242-2db2-9c5d-4b525950544f` | Answers and events | read, indicate |
| `00000a07-4242-2db2-9c5d-4b525950544f` | Channel reset | write |
| `00002a26-0000-1000-8000-00805f9b34fb` | Firmware version | read |

### Messages

Requests are JSON with a zero byte at the end, written to `a05` in pieces of 20 bytes. The camera
indicates on `a06`; then read `a06` until a piece ends in a zero byte.

```json
{"module":"wificonfig","name":"wifiScan","rescan":true}
```

See `device-specs/devices/logitech-circle.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the service, the JSON messages and the join sequence
- **Maybe**: what a camera does when it has Wi-Fi but no cloud registration
- **Maybe**: bit 0 of the advertisement means setup mode
- **Maybe**: the last 12 letters of the name are the MAC address
- **Unknown**: Which firmware uses which version.
- **Unknown**: The video stream to the cloud.
- **Not tested**: none of this was run on a device by this project.
