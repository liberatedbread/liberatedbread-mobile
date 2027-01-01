# TP-Link Deco Mesh Wi-Fi

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTPS, encrypted JSON)
> **Manufacturer**: TP-Link
> **Manufacturer Status**: Active

## Overview

Mesh routers: Deco M4, M5, M9, X20, X50, X60, BE65, BE85 and others. The main
unit has a web API that reads the internet state, the mesh units, the connected
devices and the Wi-Fi settings. It works without the cloud once the Deco is set
up.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, in the Deco app with a TP-Link ID |
| Method | `ble_provisioning` |
| Passphrase protection | unknown |
| Confidence | medium |

**Factory reset**: press the Reset button underneath for 1 second. The light
pulses yellow, then turns solid yellow. This is from the Deco X50 guide.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: the owner password, user name `admin` |
| Security mode | `app_layer` |
| One session at a time | Yes |
| Confidence | medium |

Each owner login ends the other owner sessions, including the Deco app. Give
people a manager account for the app and keep the owner login for this API. Do
not retry a refused password.

## Protocol Summary

Every call is a POST to
`/cgi-bin/luci/;stok=<token>/<path>?form=<form>`. The factory address is
`192.168.68.1`.

1. Read two RSA keys from the `auth` and `keys` forms.
2. Make a 16-digit AES key and a 16-digit IV.
3. Encrypt the JSON with AES-128-CBC. Sign the key, the IV, an MD5 of user name
   and password, and a counter with RSA.
4. Send `login`, then keep the token and the cookie.

`tests/test_tplink_deco_spec.py` checks a worked envelope.

| Form | Gives |
|------|-------|
| `admin/network` `internet` | Internet up or down |
| `admin/network` `performance` | Processor and memory use |
| `admin/network` `wan_ipv4` | Addresses |
| `admin/device` `device_list` | Mesh units |
| `admin/client` `client_list` | Connected devices |
| `admin/wireless` `wlan` | Wi-Fi settings, with passwords |

The spec lists about 100 more forms.

## Schedules

The Deco stores its own schedules for Wi-Fi off, lights off, power saving (EU
models), camera blocking and smart-home tasks. How the times are written is not
known, so read one made in the app before writing your own. Wi-Fi, lights and
power saving share a scheduler. Changing one can change the others.

## How sure are we?

**Well supported.** Login, the envelope and the reads above. Two open clients
agree and their authors run them on real units.

**Maybe.**

- All writes: guest Wi-Fi, reboot, factory reset and schedules. They come from
  one project's notes.
- The long list of forms. It varies by model and firmware.
- The Deco app's own protocol, on TCP 30001 and Bluetooth. Only its outline is
  known.
- Which chips and OpenWrt builds fit which model. Sources disagree.

## References

- [tplink-deco-api](https://github.com/roquerodrigo/tplink-deco-api)
- [ha-tplink-deco](https://github.com/amosyuen/ha-tplink-deco)
- [Deco X50 user guide (PDF)](https://static.tp-link.com/upload/manual/2024/202402/20240226/1910013318_Deco%20X50%201.20_User%20Guide_Deco%203.1app_REV1.0.0.pdf)
