# Huawei HiLink Routers and Modems

> **Status**: Spec Available (untested)
> **Protocol**: LAN HTTP
> **Manufacturer**: Huawei

## Overview

4G and 5G routers, mobile Wi-Fi units and USB sticks with a local XML API. A
client can read signal, traffic, text messages and connected devices, switch
mobile data and restart the router. Huawei home routers (WS and AX) use a JSON
version, covered in short.

## Initial Setup

Connect to the router's network and use its address, which is the default
gateway. Get a session, ask which login it wants, then log in with the admin
password.

**Factory reset**: `factory_reset` over the API erases every setting. A button
method was not recorded.

## Protocol Summary

| Call | Use |
|------|-----|
| `GET /api/webserver/SesTokInfo` | Cookie and token |
| `GET /api/user/state-login` | Which login to use |
| `POST /api/user/login` | Log in |
| `GET /api/monitoring/status` | Connection, signal bars |
| `GET /api/device/signal` | RSRP, RSRQ, SINR |
| `POST /api/dialup/mobile-dataswitch` | Mobile data on or off |
| `POST /api/sms/sms-list` | Text messages |
| `POST /api/device/control` | 1 restart, 2 erase, 4 power off |

Every POST needs the newest token in `__RequestVerificationToken`. The reply
carries the next one. The login hash also contains the token, so fetch a fresh
one first.

## How sure are we?

- **Backed by two sources**: session, tokens, the hash login and most calls.
- **From the vendor app only**: the challenge login and the JSON home routers.
- **From the community library only**: `/api/device/signal`.
- **Worked out, not captured**: the example hashes in the spec.

## References

- [Salamek/huawei-lte-api](https://github.com/Salamek/huawei-lte-api)

See `device-specs/devices/huawei-hilink-router.yaml` for the full spec.
