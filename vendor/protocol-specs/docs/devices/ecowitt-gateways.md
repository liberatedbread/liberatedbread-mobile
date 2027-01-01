# Ecowitt Wi-Fi Weather Gateways

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP with JSON, and bytes over TCP 45000)
> **Manufacturer**: Ecowitt (Fine Offset)
> **Manufacturer Status**: Active

## Overview

A small box that collects readings from Ecowitt and Fine Offset radio sensors: weather,
rain, soil, air quality, lightning and leaks. It has two local interfaces. Ecowitt
publishes both, and neither needs an account.

Machine-readable spec: `device-specs/devices/ecowitt-gateways.yaml`. Where this page and
the spec disagree, the spec wins.

## Hardware

| Model | HTTP, port 80 | Plugs and valves | TCP 45000 |
|-------|---------------|------------------|-----------|
| GW1000 | No | No | Yes |
| GW1100 | Yes | No | Yes |
| GW1200, GW2000, GW3000 | Yes | Yes | Not checked |
| WN1900, WH2650, WH2680 | Not checked | Not checked | Yes, in the maker's document |

Other brands sell the same hardware. Don't assume a renamed unit has the HTTP interface
until it answers.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, on 2.4 GHz WiFi. GW2000 can use Ethernet |
| Method | The gateway's own web page |
| Setup AP | The model and `-WIFI` with four characters, such as `GW1100A-WIFI1234` |
| Passphrase protection | plaintext |
| Confidence | medium |

1. Join the gateway's own network.
2. Open the gateway's own address (in the spec) in a browser and press Login. There is no password at first.
3. Under Local Network, enter your network's name and password.

**Factory reset**: hold the black button for about 5 seconds (GW1100), or about 10 on a
GW1000. It loses the history, calibration, sensor names and network settings.

**Rebinding to a new network**: change it on the web page while the old network still
works. Otherwise reset the gateway.

## Pairing

None. Anyone on the network can read the gateway, change its settings and erase them. Some
answers hold the keys of weather services. Keep it off the internet, and don't log
`/get_ws_settings`, `/get_network_info` or `/get_device_info`.

## HTTP Endpoints

| Method | Path | Description |
|--------|------|-------------|
| GET | `/get_livedata_info` | All readings |
| GET | `/get_sensors_info?page=1` | Sensors with battery and signal, pages 1 and 2 |
| GET | `/get_units_info` | Units the owner chose |
| GET | `/get_rain_totals`, `/get_piezo_rain` | Rain totals |
| GET | `/get_version`, `/get_device_info` | Firmware and radio |
| GET | `/get_iot_device_list` | Plugs and valves |
| POST | `/parse_quick_cmd_iot` | Read or switch a plug or valve |
| POST | `/set_device_info` | Restart, or erase everything |

Each value comes with its unit, which follows the owner's settings. Read the unit every
time. `--` and `None` mean no reading.

## TCP 45000

A request is `ff ff`, a command, a size and a checksum. `ff ff 27 03 2a` asks for live
data. The checksum is the low byte of the sum of everything after `ff ff`.

To find a gateway, send `ff ff 12 03 15` to UDP port 46000 as a broadcast. It answers with
its MAC address, IP address, port and name.

The spec has the command list and every live-data item.

!!! warning "Two commands can do harm"
    `0x41` erases all settings. `0x43` makes the gateway fetch new firmware from an address
    you give it. Nothing says that it checks the file.

## Pushing to your own server

The gateway can send its readings to you, in the Ecowitt or Wunderground form, and on newer
firmware over MQTT. Set it on the web page. Home Assistant's Ecowitt integration uses this.

## How sure are we?

**Well supported**, from the maker's documents: the HTTP requests, the sensor numbers, the
TCP frame, the command list, and steps of 0.1 for temperature and pressure.

**From open clients only**: the plug and valve commands, the meaning of the unit numbers,
and which models have HTTP.

**Maybe**:

- Two ids are read differently by different clients: `0x6D` is the wind run or a wind
  direction, and `0x7C` is the rain of the last 24 hours or of the day.
- For `0x10`, the maker and Ecowitt's own client say rain of the day. One client says the hour.
- The steps of wind, rain and light over TCP are not in the document. The maker's app for Ambient
  Weather consoles reads the same items in steps of 0.1.
- Nobody here knows whether the newest gateways answer on TCP 45000 or UDP 46000.

## References

- [LAN API v1.6.4 (PDF)](https://osswww.ecowitt.net/uploads/20220407/WN1900%20GW1000,1100%20WH2680,2650%20telenet%20v1.6.4.pdf)
- [GW1200 manual (PDF)](https://osswww.ecowitt.net/uploads/20231221/GW1200%20Manual.pdf)
- [ha-ecowitt-iot](https://github.com/Ecowitt/ha-ecowitt-iot), Ecowitt's own integration
- [ecowitt-controller](https://github.com/mplogas/ecowitt-controller)
- [gw1000-http](https://github.com/bmrzycki/gw1000-http)
