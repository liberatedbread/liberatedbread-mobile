# Creality Wi-Fi Box and cloud printers

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/LAN
> **Manufacturer**: Creality
> **Manufacturer Status**: Active

## Overview

The Creality Cloud app puts a Wi-Fi Box or a printer on the network. The box has a small web service on its own hotspot, and other products use Espressif's standard Bluetooth setup.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | low |

1. Join the hotspot of the Wi-Fi Box.
2. GET http://<device>:81/protocol.csp?fname=net&opt=ap_list&function=get&login=1

Join the box's hotspot for setup.

## Pairing

The setup calls carry login=1 and no password. What the box asks for after setup is not known.

## Protocol Summary

`<device>` is the fixed address listed in the spec under `fixed_addresses`.

| Call on `http://<device>:81` | Use |
|---|---|
| `/protocol.csp?fname=system&opt=main&function=get&login=1` | Box state |
| `/protocol.csp?fname=net&opt=ap_list&function=get&login=1` | Networks in range |
| `/protocol.csp?fname=net&opt=wisp_conf&function=set&version=1&…` | Join a Wi-Fi network (passphrase in the `key` field, in the clear) |
| `/protocol.csp?fname=net&opt=wan_conf&function=set&version=1&…` | Set the wired network |

The box hotspot name starts `CXSWBox`. The set call also carries the box's own cloud values
(region, pk, dn, ds, ownerId, iot_type, env_id). The same text strings also go over Bluetooth.

Products set up over Bluetooth use BluFi, Espressif's open setup protocol, on `ff01` and `ff02`,
for the laser products.

## How sure are we?

- **From the app:** the address, the calls above, the hotspot name and the use of BluFi.
- **Not known:** the replies, and which printers use BluFi.
- Printers that run Klipper are covered by the Moonraker spec.

See `device-specs/devices/creality-wifi-box.yaml` for the full spec.
