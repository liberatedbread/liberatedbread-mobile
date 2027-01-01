# Petcube pet cameras

> **Status**: Identify only (untested)
> **Protocol**: BLE
> **Manufacturer**: Petcube
> **Manufacturer Status**: Active

## Overview

Pet cameras with a treat thrower or a laser. Bluetooth is only used to put them on Wi-Fi. Video, treats and laser all go through the vendor cloud. This spec lets a client name the model and understand the setup link.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Petcube app |
| Confidence | low |

**Setup mode** (Play 2, from its guide): push the reset pin into the hole on the bottom for 3 seconds, until the light pulses green.

**Factory reset** (Play 2, from its guide, not tried here): push the reset pin into the same hole for 8 seconds, until you hear a sound. Wait until the camera restarts and blinks green.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `e7889b80-48e2-474e-8b6c-b585cc039b77` | **Bites, Allwinner board** | |
| `3fbf20cd-c75f-4a9b-a5c0-5f6f660489ec` | Setup messages | write, notify |
| `b5cc439b-cfbd-4088-a606-86facc6c77fe` | **Bites, Rockchip board** | |
| `1c9be4ef-7391-4d7b-a56c-44b0d87ee7c1` | **Bites 2** | |
| `66971b13-74ee-4ecd-aae8-cac5b756f2b7` | **Play 1.1** | |
| `4f375a04-5092-468e-9d88-be65f7bb9a3f` | **Play, Allwinner board** | |
| `197e44bf-06e5-4a7e-95d7-b27e8c7f80ad` | **Play, older Allwinner board** | |
| `edc968d2-10e7-4ad8-9b68-2c545aa3e7ca` | **Play, Chicony board** | |
| `de180c5e-6bbd-11e7-907b-a6006ad3dba0` | **Play, Rockchip board** | |
| `8f22fc9b-c180-43f4-ac04-d5b0a001ae77` | **Play 2** | |

A request is byte `01`, the lines `1.0`, `REQ` and the name, each ending in a new line, and byte `00`. Values are one more line of JSON after the name. For example, `SetWiFiSettings` takes `{"data":{"ssid":"…","passphrase":"…"}}`. The passphrase is not encrypted. Turn on notifications first. Names are `HELLO`, `Identify`, `GetStatus`, `GetCapabilities`, `GetWiFiNetworks`, `GetOwner`, `SetOwner`, `RunNetworkCheck`, `GetNetworkCheckStatus`, `SetupOff` and `Bye`.

The full machine-readable spec is `device-specs/devices/petcube-cameras.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The service of each model and the shared characteristic.
- The form of the requests.

**Maybes**:

- That the service is only advertised in setup mode.
- How the answer parts are marked.

**Not known**:

- The values that the optional field `security mode` takes.
- Any local video or treat control.

## References

- [Petcube support](https://petcube.com/support/)
- [Petcube Bites user guide](https://petcube.com/support/bites/user-guide/)
