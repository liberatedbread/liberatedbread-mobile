# Bestway Lay-Z-Spa and SaluSpa hot tubs

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi, TCP 12416 and UDP 12414
> **Manufacturer**: Bestway
> **Manufacturer Status**: Active

## Overview

Inflatable hot tubs with a Wi-Fi pump. The Wi-Fi part is a Gizwits module that also listens on the
home network. A client can find the pump and log in. It cannot switch anything yet, because the
bytes of the state are not decoded.

Keep the water at or below 40 C (104 F).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Setup network | Starts with `BW-LayZSPA-` |
| Login | Passcode read from the module |
| Confidence | low (not tried by this project) |

Hold the Wi-Fi button on the pump for 3 seconds. Join its network and send the home network
details.

## Pairing

Ask for the passcode, then log in with it. It is probably only given out shortly after the Wi-Fi
button is pressed.

## Protocol Summary

Search with a UDP broadcast to port 12414, then open TCP port 12416.

| Task | Frame |
|---|---|
| Search | `00 00 00 03 03 00 00 03` |
| Get the passcode | `00 00 00 03 03 00 00 06` |
| Keep alive | `00 00 00 03 03 00 00 15` |

A frame is `00 00 00 03`, a length, `00`, a 2 byte command and the data.

See `device-specs/devices/bestway-layz-spa.yaml` for the full spec.

## How sure are we?

The frames and command numbers come from the library inside the maker's app. The values of the
pumps are known by name, but not where they sit in the message. No pump was tried.

## References

- [ha-bestway](https://github.com/cdpuk/ha-bestway)
- [WiFi-remote-for-Bestway-Lay-Z-SPA](https://github.com/visualapproach/WiFi-remote-for-Bestway-Lay-Z-SPA)
- [Bestway Wi-Fi app help](https://bestwayusa.com/faq/wifi-app)
