# Carrier Infinity / Bryant Evolution System Control

> **Status**: Spec Available (untested)
> **Protocol**: RS-485 bus (38400 8N1), or RS-232 text through a SAM module
> **Manufacturer**: Carrier

## Overview

The wall control, furnace, outdoor unit and zone dampers share one RS-485 bus.
Current wall controls offer nothing on Wi-Fi except the vendor's cloud, so
local access needs hardware.

**This bus runs the heating and cooling. Terminal D carries 24 V AC.** Never
connect D to an adapter. Listen before you write.

## Hardware

| Terminal | Colour | Signal |
|----------|--------|--------|
| A | green | RS-485 D+ |
| B | yellow | RS-485 D- |
| C | white | Common |
| D | red | 24 V AC, do not connect |

## Initial Setup

Turn the system off, connect A, B and C to an RS-485 adapter, and listen at
38400 baud, 8N1. The thermostat sends the time to everyone about once a minute.

## The bus

A frame is destination, `01`, source, `01`, length, `00 00`, function, data,
CRC. The CRC is CRC-16/ARC, low byte first. Function `0b` reads, `0c` writes,
`06` answers and `15` refuses. A register number is three bytes: `00`, table,
row.

| Register | From | Content |
|----------|------|---------|
| `0302` | Outdoor unit 52 | Temperatures, °F times 16 |
| `0306` | Indoor unit | Blower rpm and airflow |
| `0316` | Indoor unit | Heat stage, static pressure |
| `3b02` | Thermostat | Room temperatures, humidity, mode |
| `3b03` | Thermostat | Set points, fan, hold, zone names |

A bridge can act as a SAM at address `92`. Do not do that if a real SAM is
fitted.

## The SAM

Carrier's SAM module takes text at 9600 baud: `S1Z1HTSP?` reads the heat set
point of zone 1, and `S1Z1HTSP!68` sets it.

## The old HTTP path

Wall controls with old firmware (Series A to 14.02, Series B to 4.05) can use
an HTTP proxy. Infinitude is such a proxy. Newer firmware does not use it.

## How sure are we?

**Well supported.** The frame, the CRC, the addresses, `3b02`, `3b03` and the
SAM text. Two related projects use them, and Carrier documents the SAM text.

**Maybe.**

- Many registers were seen on one model only.
- Compressor speed is in different places on two outdoor units.
- The offsets in the vacation register are worked out, not stated.

Nobody on this project has run this against a system.

## References

- [nebulous/infinitude](https://github.com/nebulous/infinitude)
- [nebulous/infinitesp](https://github.com/nebulous/infinitesp)
- [Series B/C installation manual](https://my.carrier.com/profile/help/download-latest-firmware/bc_infinity_installation_manual.pdf)

See `device-specs/devices/carrier-infinity.yaml` for the full spec.
