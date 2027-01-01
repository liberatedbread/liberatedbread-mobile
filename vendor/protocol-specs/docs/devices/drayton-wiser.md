# Drayton Wiser Heating Hub

> **Status**: Spec Available (unverified)
> **Protocol**: Wi-Fi (HTTP, JSON)
> **Manufacturer**: Drayton (Schneider Electric)
> **Manufacturer Status**: Active

## Overview

The HubR wires to the boiler and talks Zigbee to room thermostats, radiator
thermostats, plugs, lights and shutters. On the LAN it serves a plain HTTP JSON
API on port 80. A client needs the hub's own secret, and nothing from the cloud.

Both generations are covered: WT714R1S0902, WT724R1S0902 and WT734R1S0902
(first), CCTFR6311G2D, CCTFR6312G2D and CCTFR6313G2D (second).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes (Wi-Fi in the app, then read the secret once) |
| Method | `softap_http` |
| Setup network | `WiserHeatXXXXXX` |
| Passphrase protection | unknown |
| Confidence | medium |

1. Press **Setup** on the hub and join its `WiserHeat` network.
2. Open `/secret` on the hub's setup address (in the spec) and keep the text.
3. Press **Setup** again and rejoin the home Wi-Fi.

On the LAN, look for an mDNS `_http._tcp` service whose name contains
`WiserHeat`.

**Factory reset**: hold **Setup** until the setup light is solid red, then wait
for every light to flash red once. This erases the configuration and every
joined device.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes, once: the hub secret |
| Security mode | `app_layer` (`SECRET` header on every request) |
| Bonding | `none` |
| Confidence | medium |

## Protocol Summary

Read everything with `GET /data/v2/domain/`. Change one item with a `PATCH`
under that path. Temperatures are tenths of a degree C.

| Target | Body | Meaning |
|--------|------|---------|
| `Room/{id}` | `{"RequestOverride":{"Type":"Manual","SetPoint":205}}` | 20.5 °C |
| `Room/{id}` | `{"RequestOverride":{"Type":"Boost","DurationMinutes":60,"IncreaseSetPointBy":20}}` | 2 °C more for an hour |
| `Room/{id}` | `{"RequestOverride":{"Type":"None"}}` | Cancel |
| `HotWater/{id}` | `{"RequestOverride":{"Type":"Manual","SetPoint":1100}}` | On; `-200` is off |
| `SmartPlug/{id}` | `{"RequestOutput":"On"}` | Plug on |
| `Light/{id}` | `{"RequestOverride":{"State":"On","Percentage":40}}` | Light at 40 % |
| `Shutter/{id}` | `{"RequestAction":{"Action":"LiftTo","Percentage":100}}` | Open |
| `System` | `{"RequestOverride":{"Type":2}}` | Away on; `0` is off |

Other reads: `/data/v2/network/`, `/data/v2/schedules/`, `/data/v2/opentherm/`
(404 without OpenTherm). A wrong secret gets 401.

Two values are not temperatures: `-200` is off, and 2000 or more is a sensor
error.

## How sure are we?

**Well supported.** The secret, the header, the domain read and the units. Two
separate clients agree. The room, hot-water and plug writes are in daily use in
the maintained client.

**Maybe.**

- Changing the hub's Wi-Fi is a reconstruction: the client builds a broken
  address for that call. Do not rely on it.
- The fallback-temperature setting's meaning is read from its name.
- Replacing a schedule needs the same shape a read returns. We do not write the
  day layout out.
- Battery percentages are the client's estimate from voltage.
- Lights and shutters are from one client only.

Nothing here has been run against a hub by this project. The vendor app was not
analysed.

See `device-specs/devices/drayton-wiser.yaml` for the full spec.

## References

- [msp1974/wiserHeatAPIv2](https://github.com/msp1974/wiserHeatAPIv2)
- [connor9/python-draytonwiser-api](https://github.com/connor9/python-draytonwiser-api)
- [Wiser Home System User Guide (UK)](https://productinfo.se.com/wiser_home/wiser-home-sug-uk/English/)
- [Wiser HubR LED guide](https://schneider-electric.zendesk.com/hc/en-gb/articles/29038824499357-2nd-Generation-Wiser-HubR-LED-Behaviour-Guide)
