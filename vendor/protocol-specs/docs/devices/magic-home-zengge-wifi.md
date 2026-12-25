# Magic Home / Zengge Wi-Fi LED Controller

> **Status**: Spec Available (unverified) — protocol active; block from the internet to keep it
> **Protocol**: WiFi
> **Manufacturer**: Zengge (white-labeled: Magic Home, Magic Hue, MagicLight, Flux, and dozens more)
> **Manufacturer Status**: Active

## Overview

Zengge's Wi-Fi LED controllers and bulbs, sold under dozens of brands (Magic Home, Magic Hue, MagicLight, Flux). flux_led reverse-engineered the protocol and Home Assistant uses it.

## Protocol Summary

Plaintext binary on TCP 5577 (last byte = additive checksum), no auth: power `71 23 0F`, colour `31 RR GG BB WW ...`, state query `81 8A 8B`. 

There is no mDNS. Broadcast `HF-A11ASSISTHREAD` to UDP 48899, from port 48899 for
the sake of older modules, and a controller answers `ip,mac,module`. A module
name beginning `AK001-ZJ`, or `HF-…-ZJ`, is a Zengge one. Mi-Light bridges answer
the same probe with a bare `HF-LPB130` or similar.

The state reply is 14 bytes: `81`, model, `23` on or `24` off, pattern, mode,
speed, red, green, blue, warm white, version, cool white, colour mode, checksum.
Older boards that answer `66` use another layout.

See `device-specs/devices/magic-home-zengge-wifi.yaml` for the full machine-readable spec.

## References

- <https://github.com/Danielhiversen/flux_led>
- <https://github.com/vikstrous/zengge-lightcontrol>
