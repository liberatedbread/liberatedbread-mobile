# Rademacher HomePilot / Start2Smart SmartHome Box

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi/LAN, HTTP (cleartext) on port 80
> **Manufacturer**: Rademacher
> **Manufacturer Status**: Active

## Overview

A LAN gateway that drives DuoFern (868 MHz), Zigbee, Z-Wave, Philips Hue, ONVIF
cameras and a Matter bridge. The app calls it "SmartHome Box"; the firmware
reports one of five platform names (`homepilot`, `hpgateway`, `rdmgateway`,
`bridge`, `rdmbridge`). Local control is plain HTTP with an optional password;
the WR Connect cloud is only for remote access. The machine-readable contract is
in [`rademacher-homepilot.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/rademacher-homepilot.yaml).

## Find it

Browse mDNS `_homepilot._tcp.local.`. The instance name is `<name> <uid>`, where
the UID is the gateway's ethernet MAC with the colons removed. Talk to it over
HTTP on port 80.

## Log in (only if a password is set)

Probe `GET /service/system/networkmgr/v1/interfaces/ethernet/config`
unauthenticated. A 200 means no password. An error means you must log in:

1. `POST /authentication/password_salt` → `{password_salt}`.
2. Compute `h = sha256hex(password)`, then `s = sha256hex(salt + h)`
   (lowercase hex).
3. `POST /authentication/login` with `{"password": s, "password_salt": salt}`.
4. Reuse the `HPSESSION=<token>` cookie from `Set-Cookie` on every call.

## Use it

| Goal | Call |
|---|---|
| List devices | `GET /v4/devices?devtype=Actuator` |
| One device + capabilities | `GET /devices/{did}` |
| Open a cover | `PUT /devices/{did}` `{"name":"POS_UP_CMD"}` |
| Cover to 50% | `PUT /devices/{did}` `{"name":"GOTO_POS_CMD","value":50}` |
| Switch on / off | `{"name":"TURN_ON_CMD"}` / `{"name":"TURN_OFF_CMD"}` |
| Run a scene | `POST /scenes/{sid}/actions` `{"request_type":"EXECUTESCENE","trigger_event":"TRIGGER_SCENE_MANUALLY_EVT"}` |

Firmware 4.x uses the older `*.do` endpoints instead; the spec lists both.

## How sure are we?

- **Well supported:** discovery, the cleartext transport, the salted-SHA-256
  login, the REST endpoints and the capability command bodies. They come from the
  unobfuscated vendor app and agree with the open pyrademacher client.
- **Fuzzy:** whether `HPUID` is required on local calls, the HPSESSION cookie
  lifetime, whether `/devices` and `/v4/devices` differ on current firmware.
- **Not known:** the factory-reset procedure, and the exact `password_salt`
  response when no password is set.

## References

- [pyrademacher](https://github.com/peribeir/pyrademacher)
- [homeassistant-rademacher](https://github.com/peribeir/homeassistant-rademacher)
