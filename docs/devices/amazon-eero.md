# eero mesh routers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: eero (Amazon)
> **Manufacturer Status**: Active

## Overview

Mesh Wi-Fi routers. Over Bluetooth a nearby client can learn the model, the cable state, the
serial number and the firmware version. Creating a network and daily management go through the
eero cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Advertised name, newer | `version-model-cable`, such as `4.0.0-13-1` |
| Advertised name, older | `version-in_network-status-serial` |
| Confidence | medium (not tried by this project) |

Use the eero app. An account is needed.

## Pairing

The app shows no bonding step. Whether the router insists on one is not known.

## Protocol Summary

Service `d99a3d3f-c1ef-4533-809d-82de05d509ca`.

| Characteristic | Use |
|---|---|
| `00002a25-0000-1000-8000-00805f9b34fb` | Serial number |
| `00002a26-0000-1000-8000-00805f9b34fb` | Firmware version |
| `bdf1fc70-203f-48b7-a6cf-e14a9668d47a` | Port count, then one state byte per port |
| `d44a748e-35d9-4b2e-b18f-fb84c957fff1` | Mesh status |
| `8962e141-ebed-496d-aa04-1b00ceea0d24` | VLAN status |
| `d69e355a-8ba1-4bb9-ac99-42c3e1e6273d` | LTE status |
| `60269c9a-28b5-4ff6-87ba-2d1bed78d7d7` | PPPoE status |
| `efe29076-72d4-4da0-9e80-946138c92c92` | Actions |

Actions can switch the internet port to DHCP (`01 00`), set a fixed address (`01 01`), or set a VLAN tag (`02 01` and 16 bits).
All of them can cut the router off from the internet.

The spec lists the model numbers used in the name.

See `device-specs/devices/amazon-eero.yaml` for the full spec.

## How sure are we?

The names, model numbers and Ethernet states are clear in the vendor's app. Most status layouts
are clear too. The antenna status is not, and nobody has checked whether writes need pairing.

## References

- [What you need to set up eero](https://eero.com/support/articles/what-do-i-need-to-set-up-eero)
- [eero-client, a cloud client](https://github.com/343max/eero-client)
