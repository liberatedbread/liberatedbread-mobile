# Holy Stone Camera Drones

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi, RTSP
> **Manufacturer**: Holy Stone

## Overview

Camera drones with their own Wi-Fi. A client can show the picture. For flight
control only the UDP ports and the message frame are known. Treat any flight message as advanced — a drone can
hurt people.

## Initial Setup

Take the propellers off, turn the drone on and join its Wi-Fi.

**Factory reset**: not recorded.

## Protocol Summary

Drones for the HS GPS V5 app are at `192.168.100.1` and stream RTSP on port 19200.
Drones for the HS GPS V1 app are at `172.16.10.1` and use UDP 8080 and TCP 8888.
Their picture is at `rtsp://172.16.10.1:554/livestream/12`. They send one of two
message families, `5a 5f ...` or `58 ...`, both with an XOR check byte. The first
has the battery voltage and the position.

## How sure are we?

- **Read in the apps' code**: addresses, ports and video addresses.
- **From another project**: the Wi-Fi name and camera port of the HS120D.
- **Unknown**: which model uses which platform, and the bits of the
  flight-control messages.

## References

- [zturner1/h120d-protocol](https://github.com/zturner1/h120d-protocol)
- [yuiseki/re-hs156](https://github.com/yuiseki/re-hs156)
- [Holy Stone manuals](https://www.holystone.com/en/supports/Drivers.html)

See `device-specs/devices/holystone-drone.yaml` for the full spec.
