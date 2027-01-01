# Raymarine Wi-Fish and Dragonfly Pro sonars

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (UDP multicast)
> **Manufacturer**: Raymarine
> **Manufacturer Status**: Active

## Overview

Fish finders with CHIRP DownVision and their own Wi-Fi network. The Wi-Fish has no screen; the
Dragonfly Pro models do. Depth, water temperature and sonar data arrive by multicast.

Do not navigate by this data.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `none` |
| Confidence | medium (not tried by this project) |

Join the sonar's own Wi-Fi network. There is no account and no login.

## Pairing

None. Anyone on the Wi-Fi network of the sonar can use it.

## Protocol Summary

1. Listen to `224.0.0.1:5800` for two beacons. They name the data group and the control address.
2. Join the data group. Send a heartbeat to the control address every second.
3. Send a setting by writing the whole message back with the change number raised by one.

Every message starts with four 32-bit numbers, low byte first: id, length, version 116 and sender.

| Id | Content |
|---|---|
| `0x270100` | Heartbeat from the client |
| `0x270101` | Sonar samples |
| `0x270102` | One of 32 ping settings: range, gain, contrast, noise filter |
| `0x270104` | Water temperature in 0.01 °C |
| `0x270106` | Depth unit, transducer offset, simulator, range tables |
| `0x270108` | Depth in cm |
| `0x27010D` | Error bits |

See `device-specs/devices/raymarine-wifish.yaml` for the full spec.

## How sure are we?

The addresses, messages and layouts are clear in the vendor's app. Nothing was tried on a sonar. Some
bytes have no known meaning, so a client has to send them back unchanged.

## References

- [Raymarine Wi-Fish manuals](https://www.raymarine.com/en-us/download/wi-fish-manuals)
- [WiFish-extender](https://github.com/tkrawczyk02/WiFish-extender)
