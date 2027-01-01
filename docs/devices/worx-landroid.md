# Worx Landroid Robot Mowers

> **Status**: Spec Available (untested)
> **Protocol**: HTTP on the home network (2014 to 2016); BLE (2017 and later, partly known)
> **Manufacturer**: Worx (Positec)

## Overview

Two different products share the name.

- **2014 to 2016** (WG796E.1, WG797E): the mower serves a JSON page on the home
  network. It can be read and controlled.
- **2017 and later**: cloud and Bluetooth. The Bluetooth frames and the JSON
  envelope fields are known, so a command JSON can be built, but no command is
  offered and no entity is bound: command 1 starts the blades and no Bluetooth
  capture confirms the format.

**These commands start a mower with spinning blades.** Look at the lawn first.

## Initial Setup

The vendor app puts the mower on Wi-Fi. The steps were not studied.

## Old mowers: the LAN page

`http://<address>/jsondata.cgi`, HTTP Basic, user `admin`, password the mower's
PIN. `GET` returns everything. Do not log it: it holds the owner's email.

| POST body | Use |
|-----------|-----|
| `data=[["settaggi",11,1]]` | Start mowing |
| `data=[["settaggi",12,1]]` | Stop and go home |

`perc_batt` is the battery in percent. `settaggi` holds the state flags and
`allarmi` the alarms.

## New mowers: Bluetooth

Service `abf0`. Write JSON to `abf1`, and read answers on `abf2`. Each frame
starts with the number of frames and the frame's index from 1, both uint16
little-endian. `tests/test_worx_landroid_spec.py` checks an example.

The same service number is an Espressif example, so it does not identify a
mower.

## How sure are we?

**Well supported.** The LAN page of the old mowers. Two open clients use it.

**Maybe.**

- The Bluetooth service, frames and JSON envelope fields (`cmd`, `sn`, `uuid`,
  `tm`, `dt`, `id`) come only from reading the app.
- The JSON over Bluetooth is probably the same as the cloud's. The spec lists
  the cloud's command, state and error numbers for that reason.
- Alarm 5 means lifted in one source and tilted in another.

Not known: the Bluetooth name, and whether the link needs pairing.

Nobody on this project has run this against a mower.

## References

- [mjiderhamn/worx-landroid-nodejs](https://github.com/mjiderhamn/worx-landroid-nodejs)
- [trieb/worx-landroid](https://github.com/trieb/worx-landroid)
- [openHAB wiki](https://github.com/openhab/openhab1-addons/wiki/Worx-Landroid)
- [MTrab/pyworxcloud](https://github.com/MTrab/pyworxcloud)

See `device-specs/devices/worx-landroid.yaml` for the full spec.
