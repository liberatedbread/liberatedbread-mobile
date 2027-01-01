# Nice IT4WIFI gate and garage interface

> **Status**: Spec available (untested)
> **Protocol**: WiFi
> **Manufacturer**: Nice S.p.A.
> **Manufacturer Status**: Active

## Overview

A Wi-Fi interface that plugs into Nice gate and garage motors. It takes XML messages over TLS on port 443 of the local network. Each message after the login is signed. It can open, close and stop, and reads back the state.

## Hardware

| Property | Value |
|----------|-------|
| Model | IT4WIFI |
| Radio | 2.4 GHz Wi-Fi |
| Plugs into | Nice motor boards with a BusT4 socket |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | MyNice Welcome app |
| Confidence | medium |

**Factory reset**: Clears the users. The next pairing with the setup code becomes the administrator again.
See the manual: Follow the reset section of the IT4WIFI manual for your version.

## Pairing

With the setup code from the label, and no users on the device yet, the client becomes administrator. Without the code the device returns a password at once, but the user must be approved by an administrator.

## Protocol Summary

```
02 <Request gw="" id="513" protocolType="NHK" protocolVersion="1.0" source="..." target="..." type="STATUS"> ... <Sign>...</Sign></Request> 03
```

To move the gate, send type `CHANGE` with a `DoorAction` element that holds `open`, `stop` or `close`.

The spec has the signing and pairing formulas. `tests/test_nice_it4wifi_spec.py` holds a worked example.

The full machine-readable spec is `device-specs/devices/nice-it4wifi.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- Port 443, the framing, the login and the signature. Two independent clients agree.
- The state words.

**Maybes**:

- The action codes other than `001`. They come from a table in the app.
- The interface sometimes stays on "closing" after an automatic close, by one report.
- Motor registers. They were read on one motor only.

**Not known**:

- Which action codes each motor supports.
- Motor registers other than on the ROBUS.

## References

- [IT4WIFI manual (PDF)](https://www.niceforyou.com/sites/default/files/upload/manuals/is0512a01mm.pdf)
- [nice-it4wifi-ha](https://github.com/valdaaak/nice-it4wifi-ha)
- [mynicelib](https://github.com/moeriki/mynicelib)
