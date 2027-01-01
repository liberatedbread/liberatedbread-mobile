# Salus iT600 Smart Home Gateway

> **Status**: Spec Available (untested)
> **Protocol**: Encrypted JSON over HTTP on the home network
> **Manufacturer**: Salus Controls

## Overview

The UGE600, UG600 and UG800 gateways join Salus thermostats, radiator valves,
plugs, shutters and sensors. They answer on port 80 of the home network, with
no cloud. These commands control heating and mains power.

## Initial Setup

1. Add the gateway and its devices in the vendor app.
2. In the gateway settings, set **Disable Local WiFi Mode** to **No**.
3. Turn the gateway's power off and on.
4. Read the EUID, 16 hex digits, from the label. If it is refused, try sixteen
   zeros.

## Protocol

| Request | Use |
|---------|-----|
| `POST /deviceid/read` with `{"requestAttr":"readall"}` | List everything |
| `POST /deviceid/read` with `"requestAttr":"deviceid"` | Read chosen devices |
| `POST /deviceid/write` with `"requestAttr":"write"` | Change one device |

The body is encrypted. Try these in order:

1. AES-256-CBC. The key is MD5 of `Salus-` and the EUID in lower case, then 16
   zero bytes. The IV is fixed.
2. AES-128-CBC with only the MD5 bytes.
3. AES-256-CCM, on newer UG800 firmware.

`tests/test_salus_it600_spec.py` checks the key of a worked example.

For a write, copy the device's `data` object unchanged from `readall`.
Temperatures are °C times 100, in steps of 50.

## How sure are we?

**Well supported.** The paths, the first cipher and the write names. Two open
clients use them.

**Maybe.**

- AES-CCM is in one client only. The firmware that needs it is not known.
- SQ610 humidity arrives in a field named like a temperature, as percent or as
  percent times 100.

Nobody on this project has run this against a gateway.

## References

- [Jordi-14/salus-it600-client](https://github.com/Jordi-14/salus-it600-client)
- [epoplavskis/pyit600](https://github.com/epoplavskis/pyit600)

See `device-specs/devices/salus-it600.yaml` for the full spec.
