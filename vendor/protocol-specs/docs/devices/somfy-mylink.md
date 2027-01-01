# Somfy myLink

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi bridge to RTS 433.42 MHz radio. JSON over TCP 44100, and a binary protocol on port 44040
> **Integration**: Local up, down and stop, and scenes
> **Manufacturer**: Somfy
> **Manufacturer Status**: Product discontinued. Somfy points owners to TaHoma

## Overview

myLink plugs into a wall socket and drives Somfy RTS blinds, shades and
awnings. It can be used without the cloud. The contract is in
[`somfy-mylink.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/somfy-mylink.yaml).

!!! warning "It moves motors and cannot see them"

    RTS motors send nothing back. Nobody can read a position, and a command
    that gets lost looks like one that worked. Watch the blind while it moves.

## Get the System ID

The JSON interface needs a System ID. In the myLink app, open the menu, choose
**Integration** and set one. The **Integration Report** then shows it, with the
ids of your channels.

## Move a blind

Connect to TCP port 44100, send one JSON object, read one JSON object, close.

```json
{"id":1,"method":"mylink.move.down","params":{"targetID":"CC000001.1","auth":"EXAMPLE-ID"}}
```

- `targetID` is the device id, a dot, and the channel number from 1. `*.*` means all.
- Methods: `mylink.move.up`, `.down`, `.stop`, `mylink.scene.list`, `mylink.scene.run`, `mylink.status.info`, `mylink.status.ping`.
- There is no newline or length. Read until the JSON object is complete.
- Skip any `mylink.status.keepalive` object that arrives in between.
- Stop on a blind that is not moving usually sends it to its favourite position.

## Which model do I have?

| | Current | Legacy |
|---|---|---|
| Device id starts with | `CC` | `AAAA` |
| Channels | 16 (one 2017 guide says 5) | 5 |
| Wi-Fi | 2.4 and 5 GHz | 2.4 GHz |
| FCC ID | DWNMYLINK | DWNWRTSI |

## Finding it

There is no mDNS record. The bridge sends a small beacon to UDP port 55050.
Or look up its address in your router and reserve it.

## Setup and reset

Press the setup button until the light is solid red, then follow the app.
Solid green means connected. We do not have a complete factory reset sequence.

## How sure are we?

- **Well supported:** the JSON interface. An open-source client and Home Assistant use it. We checked it only against a fake server.
- **Fuzzy:** the beacon and the binary protocol. We read them from the vendor app. No real packet was compared. They are marked as guesses.
- **Sources disagree:** the number of channels on the current model, the SKU of the legacy one, and whether requests need `"jsonrpc":"2.0"`.
- **Not known:** parameters of the configuration methods found in the firmware, and the reset steps.

## References

- [Quick start guide](https://service.somfy.com/downloads/nam_v5/mylinkquick_start_guide_april_2020.pdf)
- [Legacy spec sheet](https://service.somfy.com/downloads/nam_v5/mylinkv2_-_legacy_spec_sheet_5.4.2020.pdf)
- [somfy-mylink-synergy](https://github.com/bendews/somfy-mylink-synergy)
