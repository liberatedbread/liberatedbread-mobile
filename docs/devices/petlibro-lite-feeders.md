# PETLIBRO Lite camera feeders (PLAF203)

> **Status**: Identify only (untested)
> **Protocol**: WiFi
> **Manufacturer**: PETLIBRO
> **Manufacturer Status**: Active

## Overview

PETLIBRO feeders that use the PETLIBRO Lite app are Tuya devices. They can be read and told to feed on the local network once you hold the device ID and the local key. Feeders that use the main PETLIBRO app are different and talk only to the cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | PETLIBRO Lite app |
| Confidence | medium |

**Factory reset**: Not found in our sources.

## Pairing

Messages are encrypted with the local key. Setting the feeder up again changes the key.

## Protocol Summary

The data point numbers and the schedule layout are in `protocol_details`. The local link is Tuya version 3.4 on TCP port 6668.

The full machine-readable spec is `device-specs/devices/petlibro-lite-feeders.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The data points of the PLAF203, tested by the author of the cited client.

**Maybes**:

- That the feeder announces itself like other Tuya devices.
- The empty food level value.
- The limit of 20 meals.

**Not known**:

- A local way to get the camera picture.
- The weight of one portion.
- Any local access to feeders that use the main app, such as PLAF103, PLAF107, PLAF108, PLAF205 and PLAF305.

## References

- [ha-petlibro-lite](https://github.com/louis-thiery/ha-petlibro-lite)
- [petlibro](https://github.com/jjjonesjr33/petlibro)
- [ha_petlibro](https://github.com/flifloo/ha_petlibro)
