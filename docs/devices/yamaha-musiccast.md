# Yamaha MusicCast

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/Ethernet, HTTP JSON on port 80 and UDP events
> **Manufacturer**: Yamaha
> **Manufacturer Status**: Active

## Overview

Yamaha's MusicCast speakers, amplifiers and AV receivers share one local web API,
called Yamaha Extended Control. Yamaha wrote a document for it. There is no login.

Many of the receivers also answer plain text commands. See [Yamaha YNCA](yamaha-ynca.md).

The machine-readable spec is
[`yamaha-musiccast.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/yamaha-musiccast.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Models | MusicCast 20 and 50, WX-010, WX-030, WXA-50, WXC-50, R-N602, and RX-V and RX-A receivers with MusicCast |
| API address | `http://<host>/YamahaExtendedControl/v1/` |
| Discovery | SSDP. The description has a `yamaha:X_yxcControlURL` element |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired`, `wps` |
| Passphrase protection | `plaintext` |
| Confidence | Medium |

Connect a network cable, or use the vendor app, AirPlay setup or WPS for Wi-Fi. The call that sets Wi-Fi sends the password in the clear.

**Factory reset:**

- *MusicCast 20 top panel*: Put the unit in standby, then open option setting mode as the manual shows: hold two panel keys for at least five seconds. Hold the power / CONNECT key for at least three seconds.
- *RX-V685 ADVANCED SETUP menu*: Put the receiver in standby. Hold STRAIGHT and press the power key. Choose INIT in the menu and confirm.

All settings go back to the defaults, including the network.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| Confidence | Medium |

A receiver can hold a MAC address filter. If it is on, only listed devices can connect.

## Protocol Summary

Every command is an HTTP GET. The reply is JSON, and `response_code` 0 means success.

| Call | Effect |
|---|---|
| `system/getFeatures` | What this model has: zones, inputs, volume range |
| `main/getStatus` | Power, volume, mute, input, sound program |
| `main/setPower?power=on` | Also `standby` and `toggle` |
| `main/setVolume?volume=50` | Raw steps, or `up` and `down` |
| `main/setInput?input=hdmi1` | Ids from `getFeatures` |
| `netusb/setPlayback?playback=play_pause` | Network, USB and Bluetooth sources |

Put `zone2`, `zone3` or `zone4` in place of `main` for the other zones.

!!! warning "Volume is not a percentage"

    The steps differ by model. Read the range first, or the sound can be far too loud.

**Events:** add the headers `X-AppName: MusicCast/<version>(<system>)` and
`X-AppPort: <your UDP port>` to a request. The unit then sends changes to that port
for ten minutes. Each new request starts the time again. Packets can be lost, so
read the status now and then too.

**Linking rooms:** the calls under `dist/` make one unit the master and others its
clients. The YAML gives the order.

## How sure are we?

- **Well supported:** the calls, values, events and error codes. They are in Yamaha's
  own document, and the vendor apps and open clients use them. Nobody here sent any to a unit.
- **Fuzzy:** the search rule looks for "MusicCast" in the model description. We have only
  Yamaha's example for that. `volume=up` and `down` need API version 1.17.
- **Not known:** what the `/secure/` form of some paths needs.

## References

- [Extended Control API Specification (Basic) v2.0](https://raw.githubusercontent.com/rsc-dev/pyamaha/master/doc/YXC_API_Spec_Basic_v2.0.pdf). Yamaha's own document, hosted with the pyamaha project.
- [aiomusiccast](https://github.com/vigonotion/aiomusiccast). The client that Home Assistant uses.
- [Home Assistant MusicCast integration](https://www.home-assistant.io/integrations/yamaha_musiccast/). Lists what works for other owners.
- [WX-021 owner's manual](https://usa.yamaha.com/files/download/other_assets/2/1179542/WX-021OMEN_WX-021_owners_manual_En_UCRABGLEFP_F0.pdf). MusicCast 20 (WX-021) only. Has the reset steps.
- [RX-V685 owner's manual](https://usa.yamaha.com/files/download/other_assets/3/1161703/web_AV17-0164_RX-V685_om_UCRABGLFH_En_D0.pdf). RX-V685 only. Has the ADVANCED SETUP menu.
