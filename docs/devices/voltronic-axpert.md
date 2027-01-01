# Voltronic Axpert and SmartESS inverters

> **Status**: Identify-only (untested)
> **Protocol**: Serial (RS232), Wi-Fi plug
> **Manufacturer**: Voltronic Power
> **Manufacturer Status**: Active

## Overview

Solar inverters with a documented serial port. The Wi-Fi plug can be pointed at your own server.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `wired` |
| Confidence | medium (not tried here) |

Use the serial cable at 2400 baud. For Wi-Fi, join the plug to your network first.

## Pairing

None.

## Protocol Summary

Send `QPIGS`, a CRC-16/XMODEM (high byte first) and `0d`. The answer starts with `(` and has the
values in a fixed order, separated by spaces.

To use the Wi-Fi plug, send `set>server=<your address>:8899;` to its UDP port 58899. It then
connects to you and passes serial frames on to the inverter.

## How sure are we?

- **Good:** The serial commands and the status fields. The maker describes them.
- **Maybe:** Not every plug may accept the redirect.
- **Maybe:** Some brands with the same case speak another protocol. Ask QPI first; the answer should be PI30.
- **Not known:** Which plugs accept the redirect.
- **Not known:** Which brands use another protocol. Newer models speak PI18 or Modbus instead.
- **Not known:** Any factory reset of the plug.

See `device-specs/devices/voltronic-axpert.yaml` for the full spec.
