# LG soundbars

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi TCP 9741 (encrypted JSON) or Bluetooth serial
> **Manufacturer**: LG Electronics
> **Manufacturer Status**: Active

## Overview

LG makes two kinds. **Wi-Fi models** take JSON on TCP port 9741. It is encrypted, but with
one key for every unit ever made, so it protects nothing. **Bluetooth-only models** take
short binary frames over a Bluetooth serial port.

The machine-readable spec is
[`lg-soundbar.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/lg-soundbar.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Discovery | mDNS `_lg-smart-device._tcp`, name `LG_SMART_AUDIO-<uuid>` |
| Port | TCP 9741 |
| Wi-Fi setup | Bluetooth LE service `b02077d0-13be-11e5-ba08-0002a5d5c51b` |
| Bluetooth-only models | Smaller bars without Wi-Fi. Probably the SN4 and SN5 too |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning`, `softap_http` |
| Passphrase protection | `plaintext` |
| Confidence | Medium |

Hold the Wi-Fi button until the bar beeps, then send the network over Bluetooth LE. The password is only masked with a fixed value. Older bars open an access point instead.

**Factory reset:**

- *Hold the Wi-Fi button (SP9YA)*: Hold the Wi-Fi button on the bar until it beeps once.
- *Hold RESET (WK7)*: Hold the RESET button for 5 seconds.

The button hold deletes the saved network. The FACTORY_SET_REQ message probably clears every setting.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| Confidence | Medium |

For Wi-Fi control. There is no login.

## Protocol Summary

**Wi-Fi:** each message is `10`, the length as 4 bytes big-endian, and JSON sealed with
AES-256-CBC. The key and IV are in the YAML.

| JSON | Effect |
|---|---|
| `{"cmd":"get","msg":"SPK_LIST_VIEW_INFO"}` | Volume, mute, power and name |
| `{"cmd":"set","msg":"SPK_LIST_VIEW_INFO","data":{"i_vol":10}}` | Set the volume |

The bar also sends changes by itself. A frame can be longer than 255 bytes. The open
client python-temescal writes only the last length byte, so do not copy that.

**Bluetooth-only:** `AT`, category, command, length, payload, checksum. The checksum makes
the sum of length, payload and checksum zero.

## How sure are we?

- **Well supported:** the Wi-Fi frame, key and messages. The vendor app and an
  independent open client agree.
- **Fuzzy:** the Bluetooth frames come from the app only, and we traced just a few. Which
  models use them is partly a guess. The steps and units of the level settings are not known.
- **Not known:** what frames of type `11` are, and how many clients can connect.

The worked examples are checked by
[`test_lg_soundbar_spec.py`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/tests/test_lg_soundbar_spec.py).

## References

- [google/python-temescal](https://github.com/google/python-temescal). Archived open-source client for the Wi-Fi protocol.
- [SP9YA manual](https://gscs-b2c.lge.com/downloadFile?fileId=xSj4RoY00okfS3PRPPVhBg). LG SP9YA: Wi-Fi setup, reset and standby.
- [SK10Y manual](https://gscs-b2c.lge.com/downloadFile?fileId=LQlEZbPM996Lg549y8MA). LG SK10Y, the 2018 line set up with the older app.
- [WK7 manual](https://gscs-b2c.lge.com/downloadFile?fileId=YOmvaGNrsIkqYkZL0toNg). LG WK7 smart speaker: setup and reset.
- [S40T manual](https://gscs-b2c.lge.com/downloadFile?fileId=wfOEgQoFMokiC96aVor1UQ). LG S40T, a Bluetooth-only bar: pairing and standby.
