# Starlink Dish and Router

> **Status**: Spec Available (untested)
> **Protocol**: LAN (gRPC)
> **Manufacturer**: SpaceX
> **Manufacturer Status**: Active

## Overview

A Starlink dish answers on your own network, with no login. You can read its
speed, ping, alerts and sky map. You can also stow it, restart it and set a sleep
schedule.

**Anyone on the network can do this too.** Keep guests on a separate network if
that matters to you.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, in the Starlink app, with an account and a plan |
| Local control | No account needed |
| Confidence | medium |

**Router reset**: press the reset button with a paper clip. A mesh router without
a button resets when you unplug and plug it in at least 3 times, 2 to 3 seconds
apart. On a Starlink Mini press the reset icon on the back until it clicks and hold
for 3 seconds.

## Protocol Summary

| Part | Address | Security |
|------|---------|----------|
| Dish | `192.168.100.1:9200` | None (HTTP/2 without TLS) |
| Router | `starlinkrouter:9005` | TLS with SpaceX's own certificate |

Every command is one gRPC call to `/SpaceX.API.Device.Device/Handle`. The request
holds one field. Its number is the command.

| Command | Request | Reply |
|---------|---------|-------|
| Status | 1004 | 2004 |
| History, last 15 minutes | 1007 | 2006 |
| Sky map | 2008 | 2008 |
| Stow, unstow | 2002 | 2002 |
| Restart | 1001 | 1001 |
| Sleep schedule | 2013 | None defined |
| Read settings | 2011 | 2011 |

The reply number is often not the request number. The spec has the full list, the
status fields and example bytes.

If you use your own router and cannot reach the dish, add a static route to
`192.168.100.0/24` through the WAN port.

## Take care

- Stow stops the internet until you unstow. Send it from the same network.
- Factory reset and firmware commands exist. Do not use them for testing.

## How sure are we?

**Well supported.** The dish address, status, stow, restart and sleep. Three open
clients and the 2026 app agree.

**Maybe.**

- The router on port 9005. Older clients use port 9000 without TLS. We do not know
  which ones still work, or if the router wants a login.
- Location. Newer firmware may refuse it.

## References

- [starlink-grpc-tools](https://github.com/sparky8512/starlink-grpc-tools)
- [starlink-cli](https://github.com/starlink-community/starlink-cli)
- [starlink-rs](https://github.com/ewilken/starlink-rs)
- [Starlink Standard kit guide (PDF)](https://api.starlink.com/public-files/installation_guide_standard4_kit.pdf)
