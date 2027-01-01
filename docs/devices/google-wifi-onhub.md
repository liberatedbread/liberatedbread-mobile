# Google Wifi and OnHub

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP)
> **Manufacturer**: Google, with TP-Link and ASUS for OnHub
> **Manufacturer Status**: Active

## Overview

Covers Google Wifi (NLS-1304-25, AC-1304, GJ2CQ), the TP-Link OnHub (TGR1900) and
the ASUS OnHub (SRT-AC1900). The router answers a small web API on the LAN. It
tells you whether the internet is up and whether an update is running. Everything
else goes through Google's cloud. Nest Wifi and Nest Wifi Pro are not covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, in Google Home with a Google account |
| Method | `cloud_account` |
| Confidence | medium |

**Factory reset**: in Google Home, open the router's settings and choose Factory
reset network. Google says a unit that is off or offline for 6 months erases
itself when it next connects.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No, for reading status |
| Confidence | medium |

Changes probably need a token that only Google's cloud gives out.

## Protocol Summary

From the router's own Wi-Fi:

```
GET http://onhub.here/api/v1/status
X-XSRF-Protection: 1
```

The address `192.168.86.1` also works with `Host: onhub.here`. A second copy of the
API runs over HTTPS on port 8443, under a private Google certificate.

| Path | Use |
|------|-----|
| `status` | Internet and update state |
| `get-shmac?ip=` | The cloud's id for one client |
| `diagnostic-report` | A large binary file |
| `wan-configuration` | Read or change the internet connection |

## How sure are we?

**Well supported.** The requests, the header, the ports and the status fields.
They come from Google's own app.

**Maybe.**

- Changing the internet settings without a cloud token.
- The name of the fixed address field. The app says `ipAddress`, a community list
  says `ipAddr`.
- Old setup calls and community finds from 2017. The spec lists them apart.
- OpenWrt support.

## References

- [google-wifi-api](https://github.com/olssonm/google-wifi-api)
- [Google: factory reset](https://support.google.com/googlenest/answer/6246619?hl=en)
- [TP-Link OnHub user guide (PDF)](https://static.tp-link.com/2018/201805/20180516/1910011984_TGR1900%20SetupGuide_V1.pdf)
