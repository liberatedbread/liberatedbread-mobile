# Davis WeatherLink Live 6100

> **Status**: Spec Available (untested)
> **Protocol**: WiFi or Ethernet (HTTP and UDP, maker's Local API)
> **Manufacturer**: Davis Instruments
> **Manufacturer Status**: Active

## Overview

A hub that receives up to eight Davis weather transmitters by radio and puts their
readings on the home network. Davis publishes the local API. It needs no account, key or
internet connection, and it only reads.

Machine-readable spec: `device-specs/devices/davis-weatherlink-live.yaml`. Where this page
and the spec disagree, the spec wins.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | 6100, 6100EU, 6100UK, 6100USB |
| Chipset | Espressif ESP-WROOM-02 |
| Radio | 2.4 GHz WiFi, Ethernet, Bluetooth for set-up, Davis sensor radio |
| FCC ID | IR2DWW6100 |
| Category / hierarchy | `sensor` + `["measurement", "environmental"]` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | The WeatherLink app with an account. Your own Bluetooth client may also work |
| Found by | mDNS `_weatherlinklive._tcp.local.` |
| Passphrase protection | plaintext, as far as the app shows |
| Confidence | medium |

The hub needs mains power for set-up. If the blue light is off, touch the pad on top.

**Factory reset**: the manual describes none.

**Rebinding to a new network**: run the network set-up again in the app.

## Pairing

None. Anyone on the network can read the hub.

## HTTP Endpoints

Port 80.

| Method | Path | Description |
|--------|------|-------------|
| GET | `/v1/current_conditions` | Everything. At most once every 10 seconds |
| GET | `/v1/real_time?duration=1200` | Starts a UDP broadcast of wind and rain every 2.5 seconds, for up to 86400 seconds |

The broadcast goes to the port named in the answer, normally 22222.

### Reading the answer

Each record in `data.conditions` has a `data_structure_type`. Pick records by that number,
not by their place in the list.

| Type | What | Units |
|------|------|-------|
| 1 | Weather station | °F, %, mph, degrees, W/m², bucket tips |
| 2 | Soil and leaf | °F, centibars |
| 3 | The hub's barometer | inches of mercury |
| 4 | The hub's indoor sensor | °F, % |

Rain is a number of bucket tips. `rain_size` gives the size of one:

| `rain_size` | One tip |
|---|---|
| 1 | 0.01 in |
| 2 | 0.2 mm |
| 3 | 0.1 mm |
| 4 | 0.001 in |

`null` means no reading. It does not mean zero.

## Setting it up without the app

The WeatherLink app sends the network name and password to the hub over Bluetooth. The
spec has the whole message layout under `protocol_details.ble_setup`. It comes from
reading the app. Nobody here has sent it to a hub.

## How sure are we?

**Well supported**, from Davis's own documents: both requests, all fields and units, the
rain sizes, the UDP broadcast, the errors and mDNS.

**Maybe**: the whole Bluetooth set-up, and above all how the hub's answers are put back
together. We also don't know whether a hub set up that way still waits for an account.

## References

- [WeatherLink Live Local API](https://weatherlink.github.io/weatherlink-live-local-api/)
- [Manual (PDF)](https://static.dxengineering.com/global/images/instructions/dvi-6100.pdf)
- [homeassistant-davis-local](https://github.com/ryan-lang/homeassistant-davis-local)
- [Davis AirLink](davis-airlink.md), the air-quality sensor with a similar API
