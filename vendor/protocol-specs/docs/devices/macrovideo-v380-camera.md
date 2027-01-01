# V380 Wi-Fi Cameras

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Macro-video (V380)
> **Manufacturer Status**: Active

## Overview

Low-cost Wi-Fi cameras sold under many names and used with the V380 app. They take the Wi-Fi details over Bluetooth. Cameras named HSBC use frames that start BTNC. Cameras named BMV use older frames.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (not tried by this project) |

The app and camera greet each other, then the app sends the Wi-Fi details. The steps are for cameras named HSBC. The spec also describes the older ones.

1. Connect, turn on notifications on 2a90 and send a greeting (action 1). Expect: A frame with action 2.
2. Send the Wi-Fi details (action 3). Expect: A frame with action 4.

## Pairing

No Bluetooth pairing was found in the sources.

## Protocol Summary

On cameras named HSBC, each part has a 16-byte header starting with the letters `BTNC`. Video runs on TCP port 8800.

| Service | Characteristic | Use |
|---|---|---|
| `181c` | `2a8a` | To the camera |
| `181c` | `2a90` | From the camera |

## How sure are we?

Fairly sure of the header, which is clear in the app. Not seen on a camera.

Not known yet:

- If a camera joins Wi-Fi without a token from the vendor's cloud.

See `device-specs/devices/macrovideo-v380-camera.yaml` for the full spec.
