# Nextbase Series 2 dash cams

> **Status**: Identify only (untested)
> **Protocol**: WiFi + BLE
> **Manufacturer**: Nextbase
> **Manufacturer Status**: Active

## Overview

The camera makes its own Wi-Fi network. Bluetooth is used to switch that network on and read its password. The app then shows live video and copies recordings. Control is the JSON protocol of Ambarella camera chips, over a Bluetooth Classic serial link or over TCP port 7878 on the camera network.

## Hardware

| Property | Value |
|----------|-------|
| Models | 322GW, 323GW, 324GW, 325GW, 385GW, 422GW, 522GW, 622GW |
| Radio | Bluetooth and own Wi-Fi network |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Join the camera network |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The app pairs over Bluetooth to read the Wi-Fi password. The details were not found.

## Protocol Summary

The camera always has the same address on its own network. The spec has it. JSON texts go to TCP port 7878, or over Bluetooth Classic to a serial service whose number depends on
model and firmware. Message 257 starts a session and returns a token. The spec lists the message numbers. Recordings are under `/tmp/SD0/DCIM/`.

The full machine-readable spec is `device-specs/devices/nextbase-dashcam.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The model names.
- The camera address and the folder names.
- TCP port 7878, the Bluetooth service numbers and the message numbers.

**Maybes**:

- Port 8787 for file data.

**Not known**:

- The RTSP path.
- The first token and the extra fields of each message.

## References

- [Nextbase help and support](https://nextbase.co.uk/help-and-support/)
- [622GW firmware update guide (PDF)](https://cdn.nextbase.co.uk/web/622GW_Firmware_Update_Instructions.pdf)
