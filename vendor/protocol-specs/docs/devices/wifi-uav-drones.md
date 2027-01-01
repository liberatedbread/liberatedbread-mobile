# WiFi UAV toy drones

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (UDP)
> **Manufacturer**: Various (WiFi UAV app)
> **Manufacturer Status**: Active

## Overview

Unbranded camera drones that use the WiFi UAV app. The drone has its own hotspot and takes UDP packets.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_udp` |
| Confidence | medium (not tried here) |

Switch the drone on and join its hotspot, such as `FLOW-` or `FLOW_` and six characters.

## Pairing

None. Anyone in range can join and take control.

## Protocol Summary

Send packets to UDP port 8800 of the drone. Its fixed address is in the spec. The 20 control bytes are:

`66 14 | roll | pitch | throttle | yaw | action | mode | 10 zeros | XOR | 99`

They sit inside a larger packet that starts with `ef 02` and has a counter. `ef 00 04 00` starts
the video. The full layout is in the spec. Take the propellers off before you test.

## How sure are we?

- **Good:** Address, port, control bytes and checksum. Three projects agree.
- **Maybe:** Landing. One project uses 03, another 01.
- **Maybe:** Not every drone for this app was checked.
- **Not known:** Which value lands the drone on which model.
- **Not known:** The hotspot names of other brands.

See `device-specs/devices/wifi-uav-drones.yaml` for the full spec.
