# Enphase Envoy

> **Status**: Local discovery and production endpoints documented
> **Protocol**: WiFi (mDNS + REST over HTTPS 443 on firmware 7+; plain HTTP on port 80 before that)
> **Manufacturer**: Enphase Energy
> **Manufacturer Status**: Active

## Overview

Enphase Envoy gateways provide local solar production telemetry.
Firmware 7 and later requires a token for most endpoints, but mDNS still
provides a stable serial number for discovery and identity.

## Discovery

Browse `_enphase-envoy._tcp.local.`. The answer may advertise port 80, but
firmware 7 and later serves the API over HTTPS on 443 with a self-signed
certificate, and port 80 was closed on the D8.3.5427 gateway tested here. Use
port 80 only for firmware before 7. TXT `serialnum` is the stable
identity; TXT `protovers` reports the protocol/firmware version.

Use:

```bash
python scripts/enphase_discover.py --timeout 5
```

The discovery script resolves the mDNS service and probes `/production.json`
to confirm the local REST endpoint. It uses plain HTTP on the advertised port,
so the probe fails on gateways that have closed port 80; discovery still works.

## Local API

| Method | Path | Description |
|---|---|---|
| GET | `/production.json` | Live production/consumption summary |
| GET | `/api/v1/production` | Production summary (flat object: `wattsNow`, `wattHoursToday`, `wattHoursSevenDays`, `wattHoursLifetime`) |
| GET | `/api/v1/production/inverters` | Per-inverter telemetry |
| GET | `/info` | Gateway information |

The spec's sensor entities (Solar Production, Lifetime Energy, Today's
Energy) bind `GET /api/v1/production` as their `state_command` with flat
dotted-path state mappings (`wattsNow`, `wattHoursLifetime`,
`wattHoursToday`), so a generic HTTP client can poll them directly.
`/production.json` is richer but returns a per-type ARRAY (`production[i].wNow`
/ `whLifetime`), which a flat path cannot name — consumers that can select
array entries should prefer it, and metered units report lifetime energy only
there.

Machine-readable spec: `device-specs/devices/enphase-envoy.yaml`

Home Assistant: the core [Enphase Envoy integration](https://www.home-assistant.io/integrations/enphase_envoy/) consumes this local API (owner-token auth on newer firmware).

