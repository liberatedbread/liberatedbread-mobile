# Mill Gen 3 Wi-Fi Heaters and Socket

> **Status**: Spec Available (untested)
> **Protocol**: HTTP with JSON on the home network
> **Manufacturer**: Mill International

## Overview

Third-generation Mill panel, convection and oil heaters, and the Gen 3 Wi-Fi
socket. Mill publishes this local API. Gen 3 products also support Matter.
First and second generation heaters do not have it.

**These commands turn on an electric heater.** Keep it uncovered.

## Initial Setup

The heater's own network puts it at `192.168.4.1`. Send `POST /device-config`
with the Wi-Fi details and a connectivity option:

| Option | Cloud | Local API |
|--------|-------|-----------|
| `sta_cloud_and_local_api` | on | on |
| `sta_local_api_without_cloud` | off | on |
| `sta_cloud_without_local_api` | on | off |
| `ap_local_api_without_cloud` | off | on, on the heater's own network |

`POST /set-api-key` is optional. After it the heater serves only HTTPS with a
self-signed certificate, and every request needs the key in a header named
`Authentication`. Only a factory reset removes the key.

**Factory reset** (from the Mill help centre, not tried here):

- Panel heater, generation 3: switch it off and on at the side. Hold the gear button past `CH` and
  `CO` until the display shows `FR`.
- Panel heater, generation 3 M: open the menu with the gear button, go to `Hr`, press the gear
  button, choose `YES` and press it again.
- Socket, generation 3: unplug it for 30 seconds and plug it in. Hold the button for 7 seconds,
  until it flashes and goes dark.

## Main requests

| Request | Body | Use |
|---------|------|-----|
| `GET /control-status` | | Temperatures, power, mode, locks |
| `POST /set-temperature` | `{"type":"Normal","value":21.5}` | Set temperature, °C |
| `POST /operation-mode` | `{"mode":"Control individually"}` | Also `Off`, `Weekly program`, `Independent device` |
| `POST /weekly-program` | `{"timers":[...]}` | Minutes since Monday 00:00 |
| `POST /vacation-mode` | start and end | Unix minutes |
| `POST /child-lock` | `{"value":true}` | Lock the buttons |

The spec lists all of them.

## How sure are we?

**Well supported.** Paths and fields come from the vendor.

**Maybe.** The vendor's document contradicts itself here:

- `0.0` and `99.0` in `/set-temperature-in-independent-mode-now` mean always
  off and always on, or the reverse. The spec does not send them.
- The open-window texts in `/control-status` look swapped. Use `active_now`
  from `/open-window`.
- Some examples use other field names than the tables.
- The socket's extra modes 0 to 4 are not explained.

The notes on older heaters come from reading the app. Two readings disagree on
the discovery port, and the message contents are unknown.

Nobody on this project has run this against a heater.

## References

- [Mill Generation 3 REST API](https://github.com/Mill-International-AS/Generation_3_REST_API)

See `device-specs/devices/mill-heat.yaml` for the full spec.
