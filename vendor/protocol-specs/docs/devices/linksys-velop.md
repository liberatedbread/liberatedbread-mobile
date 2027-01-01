# Linksys Velop Mesh Wi-Fi

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (HTTP or HTTPS, JSON calls named JNAP)
> **Manufacturer**: Linksys
> **Manufacturer Status**: Active

## Overview

Velop WHW01, WHW03, MX4200 and MX5300, plus MR9600 and MX8500. EA routers use the
same calls without the mesh ones. With the admin password you can read internet
state, nodes and clients, switch guest Wi-Fi, turn the lights off at night, run a
speed test and restart. No cloud is needed. MBE7000 and LN models were not
checked.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, in the Linksys app |
| Method | `ble_provisioning` |
| Passphrase protection | unknown |
| Confidence | medium |

The app may offer **Skip for now** to set up without an account. Nobody we can cite
has tried it from start to end.

**Factory reset** (WHW03): hold the Reset button on the bottom. The light pulses
red, goes out, then turns bright red. Let go then. Resetting the main node resets
every child node.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: the admin password |
| Security mode | `app_layer` |
| Confidence | medium |

Stop after one refused password. The router locks the account after several.

## Protocol Summary

```
POST http://<main node>/JNAP/
X-JNAP-Action: http://linksys.com/jnap/core/GetDeviceInfo
Content-Type: application/json; charset=UTF-8

{}
```

Most calls also need `X-JNAP-Authorization: Basic <base64 of admin:password>`. A
good reply is `{"result":"OK","output":{...}}`.

| Call | Use | Login |
|------|-----|-------|
| `core/GetDeviceInfo` | Model and services | No |
| `nodes/smartmode/GetDeviceMode` | Main node or child | No |
| `router/GetWANStatus3` | Internet state | No |
| `devicelist/GetDevices3` | Nodes and clients | Yes |
| `guestnetwork/SetGuestRadioSettings2` | Guest Wi-Fi | Yes |
| `routerleds/SetLedNightModeSetting2` | Lights off at night | Yes |
| `core/Reboot` | Restart | Yes |

The number at the end is a version. Each one needs a service that
`GetDeviceInfo` lists. The spec has the pairs, and an index of about 240 call
names.

An unconfigured node takes the same calls over Bluetooth. The spec gives the
steps.

## How sure are we?

**Well supported.** The address, headers, envelope and the calls above. The
vendor's app and pyvelop agree.

**Maybe.**

- The Bluetooth channel. It comes from the app alone.
- Inputs for most calls in the index.
- Speed test units.
- Which models serve HTTPS.

## References

- [pyvelop](https://github.com/uvjim/pyvelop)
- [Velop WHW03 user guide (PDF)](https://downloads.linksys.com/downloads/userguide/Velop_UG_EN_20170106_1324PST.pdf)
- [MX8500 user guide (PDF)](https://downloads.linksys.com/support/assets/userguide/MX8500_USERGUIDE_EN.pdf)
