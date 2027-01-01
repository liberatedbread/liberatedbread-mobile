# Melnor RainCloud Water Timer Hub

> **Status**: Spec Available (untested)
> **Protocol**: WebSocket and HTTP on port 80; the hub calls a server
> **Manufacturer**: Melnor
> **Manufacturer Status**: Cloud closed 15 April 2026

## Overview

A hub on wired Ethernet with one or two battery valve units, four zones each.
The hub offers nothing to connect to. It calls two servers that no longer
exist. Local control means being those servers. **These commands turn on real
water.**

This is not the Bluetooth timer in [melnor-bluetooth](melnor-bluetooth.md).

## Initial Setup

1. Run a server on TCP port 80.
2. Make your DNS answer `ws.pusherapp.com` and `wifiaquatimer.com` with that
   computer's address.
3. Restart the hub.

Nothing is encrypted and there is no password.

## Protocol

The hub opens a WebSocket to `/app/<key>` and listens there. It reports about
every 60 seconds with `GET /submit/?idhash=...&message=...`. Binary data is
base64 with `-` in place of `+`.

| Event to the hub | Content |
|------------------|---------|
| `hash_key` | Any text. The hub repeats it in each report |
| `sched_day0` to `sched_day6` | 308 bytes, one day |
| `manual_sched` | Valve unit and four stop times |
| `timestamp` | Minutes since midnight and weekday |

Send `timestamp` every 60 seconds. If you do not, commands stop reaching the
valves after one or two hours.

The status report is 22 bytes: hub id, weekday, clock, valve unit, running
zones, battery, sensor, radio link, then the second valve unit.
`tests/test_melnor_raincloud_spec.py` decodes a made-up one.

## How sure are we?

**Well supported.** The hosts, events, report and schedule sizes. Three
separate servers agree.

**Maybe.**

- Weekday 0 is Sunday in two servers and Monday in one.
- A stop time of 0 closes a zone, or leaves it alone. To close one safely, send
  a one-minute run.
- The battery scale is a guess.
- A second valve unit probably needs a 20-byte `manual_sched`.

Nobody on this project has run this against a hub.

## References

- [jpjodoin/sunshower](https://github.com/jpjodoin/sunshower)
- [schneemaier/LocalRain](https://github.com/schneemaier/LocalRain)
- [FreshX-GmbH/melnor_decloudify](https://github.com/FreshX-GmbH/melnor_decloudify)

See `device-specs/devices/melnor-raincloud.yaml` for the full spec.
