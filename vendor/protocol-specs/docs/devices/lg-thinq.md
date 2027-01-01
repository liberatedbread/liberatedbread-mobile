# LG ThinQ Appliances

> **Status**: Identify-only (untested)
> **Protocol**: WiFi and BLE (cloud control)
> **Manufacturer**: LG
> **Manufacturer Status**: Active

## Overview

Washers, dryers, refrigerators, air conditioners, ovens, robot vacuums and other
LG appliances that use the LG ThinQ app. They talk to LG's cloud. **No general
way to control them directly on your network is known.**

Ways to use one today:

- LG's official ThinQ Connect API, with a token from your LG account.
- A server on your own computer that stands in for LG's cloud, such as
  [rethink](https://github.com/anszom/rethink). Model support varies.
- Matter, on the models that have it.

LG TVs are different. See [LG webOS](lg-webos.md) and
[LG NetCast](lg-netcast.md).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, in the LG ThinQ app |
| Account | LG account |
| Confidence | low |

## Recognising one

In setup mode an appliance makes its own Wi-Fi network. The name says what it
is, for example `LG_Smart_Fridge`, `LG_Smart_Laundry` or `LGE_AC`. The spec has
the whole list.

Over Bluetooth, LG devices use company number `0x00C4` and service `FEB9`. TVs
and speakers may use them too. Some appliances also send a kind number in the
advertisement, for example 201 for a washer.

## Protocol Summary

In setup mode the appliance takes JSON over TLS at `192.168.120.254` port 5500.

```json
{"type":"request","cmd":"getDeviceInfo","data":{"constantConnect":"Y"}}
```

The spec also records:

- The ports and messages of Hom-Bot robot vacuums, with one worked frame. They
  include start, pause and go home.
- How a ThinQ Hub speaker answers a search on UDP port 5500.
- The message shape of older refrigerators and air conditioners. Their command
  values are not known.
- Bluetooth services for setup, product data, air products and the door lock.

## How sure are we?

**Fairly sure.** The network names, the setup address and port, and the
Bluetooth identifiers. They are plain in LG's app.

**Maybe.**

- Everything about Hom-Bot control. Only the app shows it.
- What `resetDevice` and `formatDev` do. Do not try them on an appliance you
  need.

**Not known.** How to finish setup without LG's cloud. Setup sends a one-time
code that LG's server makes.

## References

- [LG ThinQ Connect Python SDK](https://github.com/thinq-connect/pythinqconnect)
- [rethink](https://github.com/anszom/rethink)
- [ponder](https://github.com/arrudagates/ponder)
- [LG: getting started with ThinQ](https://www.lg.com/us/support/getting-started-with-lg-thinq)
