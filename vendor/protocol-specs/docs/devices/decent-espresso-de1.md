# Decent Espresso DE1

> **Status**: Spec available, untested
> **Protocol**: BLE GATT
> **Manufacturer**: Decent Espresso (active)

## Overview

The DE1 is an espresso machine run by a tablet over Bluetooth. The maker publishes the tablet app, so the protocol is open. Another client can read pressure, flow and temperature live, change settings, and start or stop the machine.

It also covers Bengle, the newer machine with a scale and milk probe.

The machine-readable spec is [`decent-espresso-de1.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/decent-espresso-de1.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | No |
| Found by | Name starting `DE1` or `Bengle`, then service `0000a000` |
| Pairing | None |
| Connections | One. Close the tablet app first |

**Factory reset**: not known.

## Safety

Espresso, steam, hot water, flush, clean and descale move hot water under pressure. They
are marked advanced and have no entity. Machines with touch controls on the group head
refuse a remote start. Stop and sleep always work.

## Protocol summary

Values are big-endian. Short names below stand for `0000xxxx-0000-1000-8000-00805f9b34fb`.

| Characteristic | Use |
|---|---|
| `a001` | Versions |
| `a002` | Ask for a state: one byte |
| `a005` / `a006` | Read / write a register |
| `a00b` | Steam, hot water and group targets |
| `a00d` | Live pressure, flow and temperatures |
| `a00e` | State and substate |
| `a00f` / `a010` | Send a brewing profile |
| `a011` | Water level |
| `a013` | Live data on Bengle |

| Byte for `a002` | State |
|---|---|
| 0 | Sleep |
| 2 | Idle. Also stops and wakes |
| 4, 5, 6, 15 | Espresso, steam, hot water, flush |
| 10, 18 | Descale, clean |

Registers hold less-used settings. A read puts "words minus one" in the length byte. A write
puts the number of bytes. Register values are little-endian. The spec lists every address.

## How sure are we?

**Well supported**: states, live data, settings, registers and profiles. The maker's own app
and a second open client agree.

**Maybe**:

- Bengle data and registers come from one client.
- The water level is taken to be millimetres.
- The steam settings bits are not explained anywhere.
- Newer profile extensions come from one client.

## References

- [de1app](https://github.com/decentespresso/de1app), the maker's app
- [reaprime](https://github.com/tadelv/reaprime)
- [hass-decent.app](https://github.com/ulope/hass-decent.app)
