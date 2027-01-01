# Davis AirLink 7210

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP, maker's Local API)
> **Manufacturer**: Davis Instruments
> **Manufacturer Status**: Active

## Overview

A plug-in sensor for PM1, PM2.5, PM10, temperature and humidity. Davis publishes its local
API. It needs no account, key or internet connection, and it only reads.

Machine-readable spec: `device-specs/devices/davis-airlink.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, on 2.4 GHz WiFi |
| Method | The WeatherLink app with an account. Your own Bluetooth client may also work |
| Found by | mDNS `_airlink._tcp.local.`, or the host name `airlink-` and six digits |
| Passphrase protection | plaintext, as far as the app shows |
| Confidence | medium |

**Factory reset**: unknown. A button behind the small hole on the front restarts the
sensor. The manual does not say that it clears the network settings.

**Rebinding to a new network**: run the set-up again in the app.

## Pairing

None. Anyone on the network can read it.

## HTTP Endpoints

Port 80.

| Method | Path | Description |
|--------|------|-------------|
| GET | `/v1/current_conditions` | All readings. Up to three requests a second |

`data.conditions` always has one record. Temperatures are °F and dust is µg/m³.

| Field | Meaning |
|-------|---------|
| `pm_2p5_last` | Newest reading |
| `pm_2p5` | Average of the last minute |
| `pm_2p5_last_1_hour`, `_last_3_hours`, `_last_24_hours` | Longer averages |
| `pm_2p5_nowcast` | Weighted average of 12 hours |

PM10 has the same set. PM1 has only the first two. Older firmware sends record type 5 and
writes `pm_10p0` in place of `pm_10`.

The sensor does not give an air quality index. Each country works it out differently, so
the client has to.

## How sure are we?

**Well supported**, from Davis's own page: the request, every field and unit, the older
names and mDNS.

**Maybe**: setting the sensor up with your own Bluetooth client. The messages were read
from the app and never sent.

## References

- [AirLink Local API](https://weatherlink.github.io/airlink-local-api/)
- [Manual (PDF)](https://cdn.shopify.com/s/files/1/0515/5992/3873/files/07395_384_Manual_AirLink_UG_RevC_web.pdf?v=1656098534)
- [Davis WeatherLink Live](davis-weatherlink-live.md)
