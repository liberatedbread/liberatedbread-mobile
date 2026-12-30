# Kamado Joe iKamand

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP)
> **Manufacturer**: Kamado Joe (made by Desora)
> **Manufacturer Status**: Abandoned

## Overview

A fan and thermometer that hold a charcoal grill at a set temperature. Kamado Joe ended
the app and the service in June 2023. The controller still answers three plain web
addresses on the home network, and those cover everything it does.

The facts come from an open
[Home Assistant integration](https://github.com/plmilord/Hass.io-custom-component-ikamand).
This project has not tried them on a controller.

Machine-readable spec: `device-specs/devices/kamado-joe-ikamand.yaml`. Where this page
and the spec disagree, the spec wins.

!!! warning "It feeds a charcoal fire"
    A higher target makes the grill burn hotter, and there is no password. Give every
    cook an end time.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Setup AP | `iKAMAND-xxxx`, open, controller at `192.168.10.1` |
| Passphrase protection | plaintext (Base64 is not protection) |
| Confidence | medium (public source; not replayed) |

1. Plug the controller in. Hold the button on its left side for 4 to 8 seconds and let
   go. The blue light flashes quickly.
2. Join the network whose name starts with `iKAMAND-`.
3. Open `http://192.168.10.1/cgi-bin/netset`.
4. Type the name and the password of your network, **each encoded in Base64**. Leave
   USERID empty.
5. Find the controller in the router's device list and open `/cgi-bin/info` on it.

`printf %s 'my network' | base64` encodes a name. With `echo`, a line break would be
encoded too.

**Moving to another network**: do the same again.

## Pairing

None. Anyone on the network can read and control it.

## HTTP Endpoints

| Method | Path | Description |
|--------|------|-------------|
| GET | `/cgi-bin/info` | MAC address and firmware version |
| GET | `/cgi-bin/data` | Temperatures, fan speed and cook state |
| POST | `/cgi-bin/cook` | Start, change or stop a cook |

Answers and requests are form-encoded text.

| Field | Meaning |
|-------|---------|
| `pt`, `t1`, `t2`, `t3` | Pit and food probes, °C. 400 and -400 mean no probe |
| `tpt`, `tft` | Target for the pit and for the food, °C |
| `dc` | Fan speed, percent |
| `acs` | 1 while a cook is running |
| `sce` | End of the cook, Unix seconds |
| `ct` | Time now, Unix seconds. Sending it also sets the controller's clock |

The open client allows pit targets from 66 to 260 °C.

## References

- [Home Assistant integration](https://github.com/plmilord/Hass.io-custom-component-ikamand)
- [ikamand web app](https://github.com/marcobjorge/ikamand)
