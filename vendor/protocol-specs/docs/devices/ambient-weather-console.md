# Ambient Weather consoles

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (sends to you) + BLE setup
> **Manufacturer**: Ambient Weather
> **Manufacturer Status**: Active

## Overview

Weather stations with a display: WS-2902, WS-2000, WS-5000 and WS-1950. They send
readings to a server, and it can be your own. The maker's app also reads live values from a
console over TCP, with the same bytes as the Ecowitt gateways. Nobody has tried that here.

The maker behind them is Fine Offset. See also [Ecowitt gateways](ecowitt-gateways.md).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Account | Not needed for your own server |
| WS-1950 | Setup over Bluetooth |
| Larger consoles | Setup on the web page of the console |
| Confidence | medium (not tried by this project) |

On a WS-1950, connect over Bluetooth, list the networks, join one and set your server. On the
larger consoles, join their own Wi-Fi network and use the web page.

## Pairing

None.

## Protocol Summary

Bluetooth service `0000aaaa-0000-1000-8000-00805f9b34fb`: write to
`0000bbb0-0000-1000-8000-00805f9b34fb`, listen on `0000bbb1-0000-1000-8000-00805f9b34fb`. A
message has a 2 byte code, a 2 byte length (both low byte first) and the data.

| Task | Bytes |
|---|---|
| List networks | `00 00 02 00 01 01` |
| Wi-Fi status | `06 00 00 00` |
| Battery | `70 30 00 00` |
| Read your server settings | `2a 30 00 00` |

Messages that change a setting end with a checksum. On the network, a UDP broadcast of `ff ff 12
00 04 16` to port 46000 finds the consoles.

See `device-specs/devices/ambient-weather-console.yaml` for the full spec.

## How sure are we?

The Bluetooth messages and the search come from the maker's app. The app only offers Bluetooth for
the WS-1950. The form of the readings comes from the manual and open clients. No console was
tried.

## References

- [awnet_local](https://github.com/tlskinneriv/awnet_local)
- [ambientweather2mqtt](https://github.com/neilenns/ambientweather2mqtt)
- [ecowitt2mqtt](https://github.com/bachya/ecowitt2mqtt)
