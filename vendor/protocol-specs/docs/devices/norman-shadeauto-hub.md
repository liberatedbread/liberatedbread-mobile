# Norman ShadeAuto hub

> **Status**: Spec available (untested)
> **Protocol**: WiFi
> **Manufacturer**: Norman (Nien Made)
> **Manufacturer Status**: Active

## Overview

A Wi-Fi hub for Norman motor shades. It answers plain JSON over HTTP on port 10123 of the home network, with no login. Anyone on the network can move the shades. The middle rail field means different things on different shades.

## Hardware

| Property | Value |
|----------|-------|
| Model | HUB02, reported as NienMadeHub |
| Radio | Wi-Fi or Ethernet to the home, 2.4 GHz to the shades |

## Initial Setup

| Property | Value |
|----------|-------|
| Found by | mDNS `_nien_made._tcp`, or the address in the router |
| Setup required | Yes |
| Method | Norman app |
| Confidence | medium |

**Factory reset**: Not found in our sources.

## Pairing

The local calls have no login.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0d27fa90-f0d4-469d-afd3-605a6ebbdb13` | **Hub setup** | |
| `0d27fb92-f0d4-469d-afd3-605a6ebbdb13` | Hub address | read |
| `0d27fb93-f0d4-469d-afd3-605a6ebbdb13` | Setup state | read, write |
| `0d27fb94-f0d4-469d-afd3-605a6ebbdb13` | Wi-Fi scan result | read |
| `0d27fb95-f0d4-469d-afd3-605a6ebbdb13` | Wi-Fi choice | write |
| `0d27fb96-f0d4-469d-afd3-605a6ebbdb13` | One-time code | read, write |
| `0d27fb97-f0d4-469d-afd3-605a6ebbdb13` | Ethernet settings | write |
| `0d27fb98-f0d4-469d-afd3-605a6ebbdb13` | Key seed | read, write |
| `0d27fb99-f0d4-469d-afd3-605a6ebbdb13` | Thread network values | read, write |
| `12340000-1234-5678-1234-56789abcdef0` | **Shade setup** | |
| `12340001-1234-5678-1234-56789abcdef0` | Key seed | read, write |
| `12340002-1234-5678-1234-56789abcdef0` | Thread network values | read, write |
| `1234000a-1234-5678-1234-56789abcdef0` | Thread address | read |

```
POST http://192.168.1.50:10123/NM/v1/control
{"PeripheralUID": 101, "TaskID": 1, "Timestamp": 1767225600, "BottomRailPosition": 50, "MiddleRailPosition": 0}
```

The full machine-readable spec is `device-specs/devices/norman-shadeauto-hub.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The port, the five calls and the position scale, recorded on one hub.
- The stop value 170.

**Maybes**:

- Shade types other than PerfectSheer.
- Battery as percent.
- Gen 1 hubs.

**Not known**:

- The unit of BatteryVoltage. It reads 100 on full shades, so it is probably percent.
- The Bluetooth setup messages.
- What the mDNS name and its text record hold.

## References

- [ShadeAuto-HomeAssistant](https://github.com/kevinlester/ShadeAuto-HomeAssistant)
- [home-assistant-norman](https://github.com/keito/home-assistant-norman)
- [Home Assistant forum thread](https://community.home-assistant.io/t/integration-with-shadeauto/810134)
