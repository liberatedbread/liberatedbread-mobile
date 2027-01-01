# Atlas Wearables Wristband

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Atlas Wearables, Inc.
> **Manufacturer Status**: Shut down

## Overview

A strength-training wristband that recognises exercises and counts repetitions by itself.
The company, its servers and its apps are gone. The spec covers finding the wristband,
making it vibrate, its battery and firmware version, its clock, and restarting it.

Reading workouts back is not offered as a command. The spec outlines that exchange, the
separate one that pushes exercise files to the wristband, and the firmware update. No
firmware image is available: the app fetched it from the vendor's server.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from the vendor's app, not tried) |

Scan for the service and connect. No reset was found.

## Pairing

The app never asks to pair.

## Protocol Summary

Service `577fb8b4-553e-4807-9779-8647481d49b3`. Write requests to, and get replies from,
`577f0002-553e-4807-9779-8647481d49b3`.

Messages are split into packets of up to 20 bytes. Byte 0 counts packets from 0, and the
first packet then gives the message length in two bytes, low byte first.

| Request | Bytes |
|---|---|
| Vibrate, full strength, 300 ms | `00 06 00 83 ff 2c 01 00 00` |
| Battery and charging | `00 05 00 02 10 00 00 00` |
| Firmware version | `00 05 00 02 01 00 00 00` |
| Settings | `00 05 00 8e 02 00 00 00` |
| Restart | `00 02 00 05 01` |
| Ping (the wristband sends the last four bytes back) | `00 07 00 01 04 00 78 56 34 12` |

See `device-specs/devices/atlas-wristband.yaml` for the full spec.

## References

- [Firefly Ice API](https://github.com/denisbohm/firefly-ice-api)
