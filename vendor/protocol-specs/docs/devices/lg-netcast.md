# LG NetCast Smart TV

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP, XML)
> **Manufacturer**: LG
> **Manufacturer Status**: Unsupported

## Overview

LG smart TVs from before webOS: 2012 sets (NetCast 3.0) and 2013 sets (NetCast
4.0). Some 2014 LB, UB and PB sets may work too. You get every remote key, volume
and channel state, a pointer, and a picture of the screen. For later sets see
[LG webOS](lg-webos.md).

The network can turn the TV off but not on.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Network setup in the TV's menu |
| Method | `device_ui` |
| Account | None |
| Confidence | medium |

**Factory reset**: Settings, OPTION, Initial Setting.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: six digits shown on the TV |
| Security mode | `app_layer` |
| Confidence | medium |

Send `showKey`, read the digits, send `hello` with them. Send `hello` again each
time your client starts. The key stays the same.

## Protocol Summary

LG published this protocol, named UDAP. It is on TCP port 8080.

| Path | Use |
|------|-----|
| `POST /udap/api/pairing` | Pair and unpair |
| `POST /udap/api/command` | Keys, pointer, channels, apps |
| `GET /udap/api/data?target=` | Volume, channel, screen picture |

```xml
<envelope><api type="command"><name>HandleKeyInput</name><value>24</value></api></envelope>
```

To find a TV, search for `urn:schemas-udap:service:netrcu:1` on UDP 1900. If
nothing answers, send the same text as a `B-SEARCH` broadcast to UDP 1990.

The spec also covers ROAP (the older form that Home Assistant uses), the search
and pointer packets of LG's own app, and the serial port commands.

## How sure are we?

**Well supported.** UDAP, from LG's own document. The key codes match in three
sources. ROAP works in Home Assistant.

**Maybe.**

- Search on UDP 9740 and the pointer on UDP 7070. Only LG's app shows them.
- 2014 sets without webOS.
- Turning the TV on over the network. Nothing shows that it works.
- The exact ROAP wording. LG's app and the open client differ.

## References

- [LG UDAP 2.0 specification (PDF)](https://webostv.developer.lge.com/assets/netcast/NetCast-UDAP.pdf)
- [python-lgnetcast](https://github.com/Drafteed/python-lgnetcast)
- [LG LA6200 manual with RS-232C (PDF)](https://gscs-b2c.lge.com/downloadFile?fileId=KROWM000571210.pdf)
