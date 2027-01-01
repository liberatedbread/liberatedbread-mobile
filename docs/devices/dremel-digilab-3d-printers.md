# Dremel DigiLab 3D printers

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Dremel
> **Manufacturer Status**: Active

## Overview

The 3D20, 3D40 and 3D45 answer simple HTTP commands on the home network. You can read the temperatures and the progress, upload a file, and start, pause or stop a print.

## Hardware

| Property | Value |
|---|---|
| Network | Wi-Fi; Ethernet on the 3D40 and 3D45 |
| Ports | 80 commands, 11134 more values, 10123 camera |
| Port | 80 |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `device_ui` |
| Passphrase protection | not_applicable |
| Confidence | medium |

The Dremel website account is separate. Local control does not use it.

1. Plug in a network cable, or choose your Wi-Fi on the printer screen.
2. Read the address on the screen, next to "Ethernet IP" or "WiFi IP".

**Factory reset**: On the 3D40 and 3D45, open the settings on the screen and choose Factory Reset. It erases everything stored on the printer. The 3D20 manual shows no reset.

**New phone or network**: Choose the new network on the screen.

## Pairing

No pairing and no password.

## Protocol Summary

| Method | Path | What it does |
|---|---|---|
| POST | `/command` | The body is one word, for example GETPRINTERSTATUS. The answer is JSON. |
| POST | `/print_file_uploads` | Multipart form, file field print_file, name ending in .gcode. |
| POST | `/getHomeMessage` | HTTPS on port 11134 with the printer's own certificate. Usage hours, free storage and the highest temperatures. |

| Command | Body |
|---|---|
| Model, serial number, firmware, API version and network addresses. | `GETPRINTERINFO` |
| Temperatures, progress, times and job state. | `GETPRINTERSTATUS` |
| Pause the print. | `PAUSE` |
| Continue a paused print. | `RESUME` |
| Stop the print. | `CANCEL` |
| Print a file that was uploaded before. | `PRINT={filename}` |

The camera gives MJPEG on port 10123, at `/?action=stream` and `/?action=snapshot`.

See `device-specs/devices/dremel-digilab-3d-printers.yaml` for every field.

## How sure are we?

Well supported:

- Commands, field names and ports. An open client uses them.

Maybes:

- Which fields the 3D20 has.
- The units of fan speed and storage.

Still unknown:

- The units of fan speed and storage.
- How to find the printer without knowing its address.

## References

- [godely/dremel3dpy](https://github.com/godely/dremel3dpy)
