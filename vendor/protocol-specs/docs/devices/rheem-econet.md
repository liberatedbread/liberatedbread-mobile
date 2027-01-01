# Rheem EcoNet

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi, onboarded over Bluetooth LE, with a local-mode HTTP interface
> **Manufacturer**: Rheem
> **Manufacturer Status**: Active

## Overview

EcoNet covers Rheem/Ruud connected water heaters (electric, heat-pump and tankless with the
Wi-Fi add-on) and some HVAC. A unit is added over Bluetooth: the phone hands it the home Wi-Fi
credentials and a block of cloud parameters. After that it talks to Rheem's cloud.

Separately, a unit in "local mode" has its own open Wi-Fi network, named `EcoNet-...`, and answers
a small set of HTTP requests there for status,
alerts and re-provisioning. Temperature and mode control were **not** found in the local
surface recovered here, so this spec is identify/onboarding only.

Machine-readable spec: `device-specs/devices/rheem-econet.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Add over Bluetooth: Handshake, optional Wi-Fi Scan, then write network and cloud credentials |
| Framing | Newline-free JSON, sent as 20-byte chunks ending with a literal `###END###` |
| Confidence | medium |

**Factory reset**: on the thermostat, Menu > Settings, hold Installer for 5 seconds, then Defaults. Not recovered for water heaters.

## Local-mode HTTP

Join the unit's `EcoNet-...` network. It serves a few paths over HTTPS (the app accepts any
certificate) or HTTP. The fixed address is `setup_endpoint` in the spec:

| Method | Path | Purpose |
|--------|------|---------|
| GET | `/sys` | Device status |
| GET | `/sys/scan` | Wi-Fi networks the unit sees |
| POST | `/sys/network` | Set network credentials (advanced — can take the unit offline) |
| POST | `/cred` | Set cloud credentials (advanced — can sever the unit from the cloud) |
| GET | `/lm/alerts` | Alert counts |
| POST | `/lm/exit` | Leave local mode |

No authentication was observed on these paths. Generation 6 units take the alert calls as `POST`
with a body; see the spec.

## How sure are we?

**Reported (read from the app, not run)**: the BLE onboarding service/characteristics, the
chunked-JSON framing and its `###END###` terminator, and the local HTTP paths.

**Fuzzy / maybe**:

- Whether any local surface exposes temperature/mode control — only status, alerts and
  provisioning were found.
- Whether the unit also answers on the home network. The app only asks on the unit's own network.
- A self-hosted cloud *might* be possible because the cloud address is client-set at setup; this
  is a hypothesis, untested. Do not publish real cloud keys.
