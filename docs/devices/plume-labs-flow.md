# Plume Labs Flow air quality monitor

> **Status**: Spec available (untested)
> **Protocol**: BLE
> **Manufacturer**: Plume Labs
> **Manufacturer Status**: Product ended

## Overview

A small wearable sensor for NO2, VOC, PM1, PM2.5 and PM10. It stores records and sends them over Bluetooth in blocks, each with a checksum. The records already hold finished values, so no cloud is needed to read them. Plume Labs closed its app side, so a local reader is the way to keep it useful.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | Connect directly |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The sources show no bond request in the app. The device does have an install secret, which the app sends to the cloud during first setup.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `30390100-4e55-4c10-9dce-b654f35fdf99` | **Measurements** | |
| `30390101-4e55-4c10-9dce-b654f35fdf99` | Transfer control | write, notify |
| `30390102-4e55-4c10-9dce-b654f35fdf99` | Transfer data | notify |
| `30390200-4e55-4c10-9dce-b654f35fdf99` | **Clock** | |
| `30390201-4e55-4c10-9dce-b654f35fdf99` | Current time | write |
| `30390300-4e55-4c10-9dce-b654f35fdf99` | **Calibration** | |
| `30390303-4e55-4c10-9dce-b654f35fdf99` | Temperature calibration | read |
| `30390304-4e55-4c10-9dce-b654f35fdf99` | PM calibration | read |
| `30390311-4e55-4c10-9dce-b654f35fdf99` | Calibration transfer control | write, notify |
| `30390313-4e55-4c10-9dce-b654f35fdf99` | Calibration transfer data | write |
| `30390400-4e55-4c10-9dce-b654f35fdf99` | **First setup** | |
| `30390401-4e55-4c10-9dce-b654f35fdf99` | Install state | read, write |
| `30390402-4e55-4c10-9dce-b654f35fdf99` | Install secret | read |
| `30390500-4e55-4c10-9dce-b654f35fdf99` | **Device state** | |
| `30390501-4e55-4c10-9dce-b654f35fdf99` | Warming up | read, notify |
| `30390502-4e55-4c10-9dce-b654f35fdf99` | Warm-up time left | read |
| `30390511-4e55-4c10-9dce-b654f35fdf99` | Sleeping | read, write, notify |
| `30390512-4e55-4c10-9dce-b654f35fdf99` | Sleep time left | read, write |
| `0000180f-0000-1000-8000-00805f9b34fb` | **Battery** | |
| `00002a19-0000-1000-8000-00805f9b34fb` | Battery level | read |

### Commands

| Command | Bytes (hex) | Meaning |
|---------|-------------|---------|
| `get_size` | `02` | Ask how many bytes are stored. |
| `open` | `03` | Start the transfer. |
| `accept_block` | `01 05 00` | Accept the next block. |
| `block_checksum` | `06 {crc32}` | Send the CRC-32 of the block. |

A record is little-endian. Example: `03 80 b0 55 69 00 00 48 41 01 00 01 02 2c 01 f4 01` is a PM2.5 value of 12.5 with two raw numbers, 300 and 500.

The full machine-readable spec is `device-specs/devices/plume-labs-flow.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The UUIDs, message numbers, record layout and checksum, read from the vendor app and its library.

**Maybes**:

- Parent service numbers other than the measurement service.
- That times count in seconds.
- That a confirmed block is removed from the device.

**Not known**:

- What the status lights and buttons send.
- Whether a Flow that was never set up sends data.

## References

- [ha-plume-labs-flow](https://github.com/Moohan/ha-plume-labs-flow)
- [flow-plumelabs](https://github.com/nick-bailey/flow-plumelabs)
