# Cambridge Audio StreamMagic

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/Ethernet, HTTP and WebSocket on port 80
> **Manufacturer**: Cambridge Audio
> **Manufacturer Status**: Active

## Overview

Streamers, amplifiers and speakers from Cambridge Audio that share one local API. Commands
are simple web requests under `/smoip/`. Changes arrive over a WebSocket. There is no login,
so anything on your network can control the unit.

The machine-readable spec is
[`cambridge-audio-streammagic.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/cambridge-audio-streammagic.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Models | CXN, CXN100, MXN10, AXN10, EXN100, Evo, Edge NQ, 851N, CXR, L/R X, L/R M |
| Discovery | mDNS `_smoip._tcp` |
| Requests | `http://<host>/smoip/<path>` |
| Push | `ws://<host>/smoip` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired`, `softap_http`, `ble_provisioning` |
| Passphrase protection | `plaintext` |
| Confidence | Medium |

Ethernet needs no setup. For Wi-Fi use AirPlay setup, Google Home, or the access point of the unit. The newest models also take the details over Bluetooth. Over the access point the password is not encrypted.

**Factory reset:**

- *CXN100 front panel*: Hold the i (info) button, then hold reverse skip.
- *MXN10 standby button*: Unplug the unit. Hold the standby button while you plug it back in.

Returns the unit to its first setup. Assume names, presets and network details are lost.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| Confidence | Medium |

## Protocol Summary

| Request | Effect |
|---|---|
| `/smoip/system/info` | Name, model and API level |
| `/smoip/zone/state?zone=ZONE1` | Power, source, volume, mute |
| `/smoip/system/power?power=ON` | Turn on. `NETWORK` is standby |
| `/smoip/zone/state?zone=ZONE1&volume_percent=30` | Volume |
| `/smoip/zone/play_control?zone=ZONE1&action=toggle` | Play or pause |
| `/smoip/zone/recall_preset?zone=ZONE1&preset=1` | Play a preset |

!!! warning "Eco standby"

    With `ECO_MODE` the unit leaves the network. Only the remote or the front panel can
    wake it then.

## How sure are we?

- **Well supported:** the paths and values. They are in the vendor app, and a maintained
  open client uses them.
- **Fuzzy:** the exact form of an HTTP reply. The spec says that values are under `data`,
  because the app reads them that way. Nobody here has seen one.
- **Not known:** which `Origin` header the WebSocket wants, and which way the balance goes.

## References

- [noahhusby/aiostreammagic](https://github.com/noahhusby/aiostreammagic). Open-source Python client.
- [CXN100 manual](https://www.nubert.de/down/7c/c4/f0/1708437348/cambridge-audio-cxn-100-manual-a4.pdf). Cambridge Audio CXN100: network setup and reset.
- [MXN10 manual](https://www.nubert.de/down/3f/11/ba/1687881290/netzwerk-player-cambridge-audio-mxn-10-bda-englisch.pdf). Cambridge Audio MXN10: network setup and reset.
- [Evo 75 and Evo 150 manual](https://gzhls.at/blob/ldb/5/5/0/3/0eb7a729a0a7fbf2062bb01f7edbc3a7e341.pdf). Cambridge Audio Evo 75 and Evo 150: setup, standby modes and presets.
