# Hunter SIMPLEconnect Wi-Fi ceiling fans (Wi-Fi setup)

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi (HTTP)
> **Manufacturer**: Hunter Fan Company
> **Manufacturer Status**: Active

## Overview

Ceiling fans with Wi-Fi from Hunter. This spec covers only how they join the home network. The app controls
them through the cloud, and HomeKit works locally on fans that have it.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium (not tried by this project) |

The fan gets its Wi-Fi details over its own setup network.

## Pairing

None. The fan belongs to a cloud account or a HomeKit home.

## Protocol Summary

The address on the setup network depends on the Wi-Fi module, Ayla or Marvell. Both are in the spec.

| Request | Use |
|---|---|
| `GET /wifi_status.json` | State and model |
| `POST /wifi_connect.json?ssid=…&key=…` | Join Wi-Fi |
| `GET /regtoken.json` | Token for the account |

Fans with the Marvell module encrypt the details. That was not decoded.

See `device-specs/devices/hunter-simpleconnect-fan.yaml` for the full spec.

## How sure are we?

The addresses, paths and fields are clear in the vendor's app. The path of the network list is a guess from
other Ayla products. No way to turn the fan on locally was found, apart from HomeKit.

## References

- [Hunter Wi-Fi reset](https://support.hunterfan.com/hc/en-us/articles/4417356040983)
- [Hunter pairing help](https://support.hunterfan.com/hc/en-us/articles/360039101574)
