# SPAN Panel (MAIN 32)

> **Status**: Spec Available (untested)
> **Protocol**: MQTT over TLS and REST, on the panel itself
> **Manufacturer**: SPAN
> **Manufacturer Status**: Active

## Overview

A breaker panel that measures and switches each circuit. The maker documents a local interface, in public beta. Get a login over REST, then use MQTT (Homie 5) on port 8883.

It covers the **MAIN 32** (serial number `NJ-` or `NT-`). The MAIN 40, MLO 48, MAIN 16 and MLO 24 have the interface from firmware r202639, but only the passphrase gives a login there.

## Pairing

| Question | Answer |
|---|---|
| Is pairing required? | Yes |
| How do you enter pairing mode? | Press the door switch three times quickly, or use the passphrase from the app. |

Opening the door counts as the first press. The light strip flashes twice, and the panel takes one registration for about 15 minutes. Or copy the passphrase from the SPAN Home app: Settings, All Settings, On-premise settings.

Then `POST /api/v2/auth/register` with a name. The answer has the broker's user name and password.

## Topics

`ebus/5/<device>/<group>/<property>`, with `/set` at the end to write. Start with the panel's `$description` and follow `children` to circuits, lugs, battery, solar and charger.

| What | Topic ending | Note |
|---|---|---|
| Circuit on or off | `switch/relay` | `CLOSED` is on, `OPEN` is off |
| Circuit power | `meter/active-power` | a load is **negative** |
| Circuit energy | `meter/exported-energy` | Wh used by a load |
| Grid | `power-flows/grid` | **positive when exporting** |
| Battery | `power-flows/battery` | positive when charging |
| In an outage | `load-shed/priority` | `OFF_GRID`, `SOC_THRESHOLD`, `NEVER` |

## Careful with

Switching a circuit cuts or restores mains power. It does not make the circuit safe to work on.

## How sure are we?

**Well supported** (the maker's documents for r202633): topics, signs, registration, writes.

**Careful**: from r202639 the battery's own `meter/active-power` is positive when it **discharges**. On r202633 it was the other way around. Firmware before r202633 has different topics. Version 1 of the REST interface was due to end on 2026-12-31.

Nothing here was run on hardware by this project.

## References

- <https://github.com/spanio/SPAN-API-Client-Docs>
- <https://github.com/electrification-bus/span-hass>
