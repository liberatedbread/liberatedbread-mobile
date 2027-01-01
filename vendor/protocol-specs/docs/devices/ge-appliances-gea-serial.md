# GE Appliances service port (GEA)

> **Status**: Spec Available (untested)
> **Protocol**: UART
> **Manufacturer**: GE Appliances
> **Manufacturer Status**: Active

## Overview

Many GE appliances have a serial service port. The maker publishes how to use it. With a small adapter you can read the state of a washer, refrigerator or oven without the cloud.

The SmartHQ app itself has no local protocol that we know of.

!!! warning "Appliances have dangerous voltages inside"
    Do not open an appliance to find the port. Some values can start heat or water.

## Hardware

| Property | Value |
|---|---|
| Port | Serial, 230400 baud, 8N1 |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | Yes |
| Method | `wired` |
| Passphrase protection | unknown |
| Confidence | medium |

The schematic of the adapter is in the repository of GE Appliances.

1. Find the service port. Many appliances have it in the form of a network socket (RJ45). It is not a network port.
2. Connect an adapter that is made for it. Never connect network equipment.
3. Open the serial port at 230400 baud and send read_appliance_type. Expect: An answer from address c0.

**Factory reset**: No reset steps were found.

**New phone or network**: Not checked. We expect that new Wi-Fi details can be given without a reset.

## Pairing

There is no login on this port.

## Protocol Summary

| Value | Meaning |
|---|---|
| `0x0001` | Model number, text, 32 bytes, zeros at the end |
| `0x0002` | Serial number, text, 32 bytes. Keep it private |
| `0x0005` | Clock: hours, minutes, seconds, 1 byte each |
| `0x0008` | Kind of appliance, 1 byte. 0 water heater, 1 dryer, 2 washer, 3 refrigerator, 4 microwave, 5 Advantium, 6 dishwasher, 7 oven |
| `0x1004` | Refrigerator now: fresh food and freezer, 1 signed byte each, Fahrenheit |
| `0x1005` | Refrigerator target: the same layout. Can be written |
| `0x2000` | Laundry state, 1 byte. 0 idle, 1 standby, 2 running, 3 paused, 4 end of cycle |
| `0x2007` | Laundry time left, 2 bytes, seconds |
| `0x2012` | Washer lid, 1 byte. 0 open, 1 closed |

| Frame to send | Bytes |
|---|---|
| read model number | `e2 c0 0b e4 a0 01 00 01 8d 09 e3` |
| read appliance type | `e2 c0 0b e4 a0 01 00 08 1c 20 e3` |
| subscribe all | `e2 c0 0a e4 a4 01 00 5c 89 e3` |

See `device-specs/devices/ge-appliances-gea-serial.yaml` for every field.

## How sure are we?

Well supported:

- The frame, the check value and the messages. They come from the maker, and our check value matches the tests in its library.
- The values in the table. They are from the list of the maker.

Maybes:

- Which appliances have this newer port. Older ones have a slower one-wire port.

Still unknown:

- Which appliances have the newer port and which the older one.
- The speed of the older port.
- The local side of the Wi-Fi module. None is known.

## References

- [geappliances/tiny-gea-api](https://github.com/geappliances/tiny-gea-api)
- [geappliances/home-assistant-adapter](https://github.com/geappliances/home-assistant-adapter)
