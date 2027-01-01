# TP-Link Archer Routers

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP, RSA and AES encrypted forms)
> **Manufacturer**: TP-Link
> **Manufacturer Status**: Active

## Overview

Archer AX, BE and C routers on TP-Link's own firmware. The router's web page has
an API that reads status and connected devices, switches Wi-Fi networks and
restarts the router. It needs the admin password. It does not need a TP-Link ID
or the internet. Deco units have [their own page](tplink-deco.md).

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, in a browser or in Tether |
| Method | `device_ui` |
| Address | `tplinkwifi.net` or `192.168.0.1` |
| Confidence | medium |

**Factory reset**: hold the Reset button with the power on. The time differs by
model.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: the admin password, user name `admin` |
| Security mode | `app_layer` |
| One session at a time | Yes |
| Confidence | medium |

A client that polls throws the owner off the web page. Log out when done.

**Do not guess the login scheme with a real password.** Each wrong guess counts
as a failed login, and the router can lock you out.

## Protocol Summary

Every call is a POST to `/cgi-bin/luci/;stok=<token>/<path>`. The form text is
encrypted with AES and signed.

| Scheme | Seen on | Hash | Signature |
|--------|---------|------|-----------|
| classic | Older AX and C models | MD5 | RSA PKCS#1 v1.5 |
| v1_11 | Some 1.11 firmware | none | none, only the password is encrypted |
| ax72 | AX72 | SHA-256 | RSA-OAEP, cut twice |
| sg | BE230, BE600, BE3600 | SHA-256 | RSA-OAEP, then HMAC-SHA256 |

| Path | Use |
|------|-----|
| `admin/status?form=all` | Status and connected devices |
| `admin/wireless?form=guest_2g` | Guest Wi-Fi |
| `admin/system?form=reboot` | Restart |
| `admin/system?form=logout` | Log out |

Some firmware says a write worked and saves nothing. Read the value back.

Two UDP services are described so captures make sense: the mesh protocol on
20002 and a debug protocol on 1040. Both have had serious bugs. Do not send to
them. Update the router instead.

## How sure are we?

**Well supported.** The web paths and the classic login, from one client with
many users. The AX72 login, which its author tested on a real unit. The header
of the mesh packet, from three separate analyses.

**Maybe.**

- Which login scheme your router needs.
- Whether processor and memory use run from 0 to 1.
- What the Tether app says on TCP 20001 and 30001.
- Which mesh packets use AES and which use XOR.
- How long to hold Reset.

## References

- [TP-Link-Archer-C6U](https://github.com/AlexandrErohin/TP-Link-Archer-C6U)
- [NCC Group on the mesh service](https://www.nccgroup.com/research-blog/meshyjson-a-tp-link-tdpserver-json-stack-overflow/)
- [Archer C7 V4 user guide (PDF)](https://static.tp-link.com/Archer%20C7_V4_User%20Guide.pdf)
