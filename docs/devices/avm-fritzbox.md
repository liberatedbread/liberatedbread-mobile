# AVM FRITZ!Box

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP, XML and JSON; TR-064 SOAP)
> **Manufacturer**: AVM (FRITZ! GmbH)
> **Manufacturer Status**: Active

## Overview

The FRITZ!Box is a router and a smart home hub. FRITZ!DECT and FRITZ!Smart plugs,
thermostats, lamps and blinds talk to the box by radio. Your client talks to the
box. AVM documents every interface, and none of them needs the cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, on the web page `http://fritz.box` |
| Method | `device_ui` |
| Account | None |
| Confidence | medium |

Add a user under System, FRITZ!Box Users, and give it the Smart Home right.

**Factory reset**: dial `#991*15901590*` on a phone plugged into the box. This
erases everything in the box's own memory.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: a FRITZ!Box user and password |
| Security mode | `app_layer` |
| Confidence | medium |

## Protocol Summary

**Login.** Read a challenge from `/login_sid.lua?version=2`, answer it with PBKDF2
(FRITZ!OS 7.24 and later) or MD5, and get a session id. It lasts 20 minutes after
the last use. Wait `BlockTime` seconds after a refusal.

| Interface | Address | Use |
|-----------|---------|-----|
| AHA | `/webservices/homeautoswitch.lua` | Smart home, XML or text. Frozen since 2025 |
| REST | `/api/v0/smarthome/...` | Smart home, JSON. FRITZ!OS 8.20 and later |
| TR-064 | port 49000, `/tr64desc.xml` | The router itself |

| AHA command | Use |
|-------------|-----|
| `getdevicelistinfos` | All devices and states |
| `setswitchon`, `setswitchoff` | Plugs |
| `sethkrtsoll` | Thermostats. Degrees times 2, 253 off, 254 on |
| `setsimpleonoff`, `setlevelpercentage`, `setcolor` | Lamps |
| `setblind` | Blinds |
| `applytemplate` | Saved templates |

## How sure are we?

**Well supported.** Nearly everything. It comes from AVM's own documents, and
`tests/test_avm_fritzbox_spec.py` reproduces both of AVM's login examples.

**Maybe.**

- The first FRITZ!OS version with REST on each model.
- The geofence addresses. They were seen only in the app.

## References

- [AVM interface documents](https://fritz.com/pages/schnittstellen)
- [AHA-HTTP-Interface (PDF, German)](https://fritz.support/resources/AHA-HTTP-Interface.pdf)
- [Smart Home REST API](https://fritz.support/resources/SmarthomeRestApiFRITZOS82.html)
- [TR-064 First Steps (PDF)](https://fritz.support/resources/TR-064_First_Steps.pdf)
