# GoPro HERO and MAX Cameras

> **Status**: Spec Available (untested)
> **Protocol**: BLE and Wi-Fi HTTP
> **Manufacturer**: GoPro

## Overview

GoPro publishes this protocol for the HERO9 Black and newer. A client can record,
read status, copy files and show a preview.

## Initial Setup

Open the pairing screen on the camera and bond with it. For files, read the
Wi-Fi name and password over Bluetooth, turn the Wi-Fi on and join it.

**Factory reset** (HERO10 Black): swipe down, swipe left, then tap Preferences >
Reset > Factory Reset. It also removes paired phones.

## Protocol Summary

| UUID | Role |
|------|------|
| `b5f90072-aa8d-11e3-9046-0002a5d5c51b` | Command |
| `b5f90074-aa8d-11e3-9046-0002a5d5c51b` | Setting |
| `b5f90076-aa8d-11e3-9046-0002a5d5c51b` | Query |

| Write | To | Effect |
|-------|----|--------|
| `03 01 01 01` | Command | Start recording |
| `03 01 01 00` | Command | Stop recording |
| `03 17 01 01` | Command | Wi-Fi on |
| `03 5b 01 42` | Setting | Stay awake |
| `02 13 46` | Query | Battery percent |

On Wi-Fi the camera is at `http://10.5.5.9:8080`. `/gopro/media/list` lists
files and `/gopro/camera/stream/start` starts the preview.

## How sure are we?

- **From GoPro's own documents**: all of it, apart from the older cameras.
- **Checked in the app**: the UUIDs, the camera address and the port.
- We have not tried a camera.

## References

- [Open GoPro](https://gopro.github.io/OpenGoPro/)
- [gopro/OpenGoPro](https://github.com/gopro/OpenGoPro)
- [KonradIT/goprowifihack](https://github.com/KonradIT/goprowifihack)
- [KonradIT/gopro-py-api](https://github.com/KonradIT/gopro-py-api)

See `device-specs/devices/gopro-camera.yaml` for the full spec.
