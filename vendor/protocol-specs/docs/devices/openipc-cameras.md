# IP cameras with OpenIPC firmware

> **Status**: Spec available (untested)
> **Protocol**: WiFi
> **Manufacturer**: OpenIPC
> **Manufacturer Status**: Active

## Overview

OpenIPC is open firmware for many cheap network cameras. It removes the vendor cloud. Once it is on the camera, video and settings are on the local network with one password.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Set the first password |
| Confidence | medium |

**Factory reset**: Removes all settings and the password.
From the web page: System, Backup & Restore, Reset firmware.
From the command line: Log in with SSH and run the firstboot command. The camera restarts with no password.

## Pairing

Log in with the system account root, or with a second account for pictures only.

## Protocol Summary

| Address | Use |
|---|---|
| `rtsp://<camera>:554/stream=0` | Main video. `stream=1` is the small one |
| `/image.jpg`, `/mjpeg` | Still picture, Motion JPEG |
| `/night/on`, `/night/off` | Night mode |
| `/api/v1/config.json` | All settings (root) |

The full machine-readable spec is `device-specs/devices/openipc-cameras.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The web addresses and RTSP paths, as the project documents them.

**Maybes**:

- How it shows up in mDNS.
- That lamp and filter addresses are toggles.

**Not known**:

- Which functions each build has. Ask the camera for its settings list.

## References

- [OpenIPC wiki](https://github.com/OpenIPC/wiki/tree/5008c2ba72f7dfe6024beb4ee2b0aa40ad3ff507)
- [First start](https://github.com/OpenIPC/wiki/blob/5008c2ba72f7dfe6024beb4ee2b0aa40ad3ff507/en/first-boot.md)
- [Save the original firmware](https://github.com/OpenIPC/wiki/blob/5008c2ba72f7dfe6024beb4ee2b0aa40ad3ff507/en/backup-stock-firmware.md)
- [Supported hardware](https://openipc.org/supported-hardware/)
