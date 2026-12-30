# Samsung Gear VR Controller (SM-R324)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Samsung
> **Manufacturer Status**: Abandoned

## Overview

The motion controller from the Gear VR headset, whose service ended in 2020. It works
with any Bluetooth LE host: touchpad, trigger, four more buttons, and motion samples 206
times a second. That makes it a pointer, a presenter or a cheap motion sensor.

The facts come from [gearvr-controller](https://github.com/dennisonbertram/gearvr-controller),
whose author checked them on one ET-YO324. This project has not tried them.

Machine-readable spec: `device-specs/devices/samsung-gear-vr-controller.yaml`. Where
this page and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `Gear VR Controller(XXXX)` |
| Passphrase protection | not_applicable (no network) |
| Confidence | medium (public source; not replayed) |

If it does not show up, hold **Home** for a few seconds until the light blinks. That
also erases its old bond, so forget the controller in the computer's Bluetooth settings.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Bonding | `optional`, only if a host touches the keyboard-style service |
| One central at a time | Yes |

## Starting the stream

1. Subscribe to `c8c51726-81bc-483b-a052-f7a14ea3d281`.
2. Write `08 00` to `c8c51726-81bc-483b-a052-f7a14ea3d282`.
3. Wait for the notification `08 00`. It takes about 1.5 seconds.
4. Write `01 00`.

Skipping step 3 gives a second or two of data and then nothing.

## The 60-byte packet

| Bytes | Content |
|-------|---------|
| 0–47 | Three samples of 16 bytes: time in µs, accelerometer, gyroscope |
| 48–53 | Magnetometer. The scale is unknown |
| 54–56 | Touchpad: two state bits and two 10-bit positions, 0 to about 315 |
| 57 | Temperature, whole °C |
| 58 | Buttons: trigger 01, Home 02, Back 04, touchpad 08, volume up 10, volume down 20 |
| 59 | Battery, percent |

Divide the accelerometer by 2048 for g and the gyroscope by 14.285 for degrees per
second. Other notifications are 2, 66 or 68 bytes long, so check the length first.

!!! warning "Do not send 02 00"
    An earlier project suspects that it starts a firmware update. No firmware file and no
    way back are known.

## References

- [gearvr-controller](https://github.com/dennisonbertram/gearvr-controller), with
  `PROTOCOL.md`
- [gearvr-controller-webbluetooth](https://github.com/jsyang/gearvr-controller-webbluetooth),
  the earlier demo
