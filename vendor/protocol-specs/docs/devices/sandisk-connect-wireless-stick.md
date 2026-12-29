# SanDisk Connect Wireless Stick

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (WebDAV)
> **Manufacturer**: SanDisk (Western Digital)
> **Manufacturer Status**: Abandoned

## Overview

A USB stick with a battery and its own Wi-Fi. SanDisk withdrew the app in 2021, but the
stick runs an ordinary WebDAV server, so any WebDAV client can use it.
[unstuck](https://github.com/igsterious/unstuck) is a single web page that lives on the
stick and replaces the app.

The facts come from that project. This project has not tried them on a stick.

Machine-readable spec: `device-specs/devices/sandisk-connect-wireless-stick.yaml`. Where
this page and the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `softap_http` |
| Setup AP | A name that starts with `SanDisk`; the stick is `172.25.63.1` |
| Passphrase protection | unknown |
| Confidence | medium (public source; not replayed) |

1. Turn the stick on and join its Wi-Fi.
2. Open `http://172.25.63.1/files/` in a WebDAV client. Type `http://`, because the
   stick has no HTTPS.

**Joining a home network** is optional. The stick's own settings page at
`http://172.25.63.1/myconnect/` does it. Afterwards the file share asks for the user
`owner` and the stick's password.

## Requests

| Method | Path | Does |
|--------|------|------|
| PROPFIND, `Depth: 1` | `/files/…` | List a folder |
| GET | `/files/…` | Download |
| PUT | `/files/…` | Upload |
| MOVE | `/files/…` | Rename or move |
| MKCOL | `/files/…/` | New folder. Some firmware is said to refuse it |
| DELETE | `/files/…` | Delete for good, with everything in a folder |

`PROPFIND /` is redirected to the settings page. Start at `/files/`.

## References

- [unstuck](https://github.com/igsterious/unstuck)
