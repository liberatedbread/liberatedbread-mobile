# Parrot Drones (AR.Drone / ARSDK3)

> **Status**: Abandoned — Parrot exited consumer drones in 2019
> **Protocol**: WiFi
> **Manufacturer**: Parrot SA
> **Manufacturer Status**: Abandoned

## Overview

Parrot's consumer drones (AR.Drone 1.0/2.0, Bebop, Anafi), controlled entirely over the drone's own Wi-Fi AP with no cloud. Parrot open-sourced the SDK.

## Protocol Summary

AR.Drone: AT commands over UDP 5556 (AP 192.168.1.1). ARSDK3: the product advertises itself over mDNS (one `_arsdk-XXXX._udp` type per model), then a JSON handshake over TCP on the advertised port (usually 44444) settles the UDP ports: commands go to the `c2d_port` in the reply, navdata comes back to the `d2c_port` the controller sent (Bebop-family AP 192.168.42.1). The Jumping Sumo, Jumping Night, Jumping Race and SkyController use the same handshake and framing. No account or pairing secret.

See `device-specs/devices/parrot-arsdk-drone.yaml` for the full machine-readable spec.

## References

- <https://github.com/felixge/node-ar-drone>
- <https://github.com/robotika/katarina/blob/master/bebop-protocol.md>
- <https://developer.parrot.com/docs/olympe/overview.html>
