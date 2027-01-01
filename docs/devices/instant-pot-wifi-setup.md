# Instant Pot Wi-Fi cookers (Bluetooth setup)

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Instant Brands
> **Manufacturer Status**: Active

## Overview

Instant Pot appliances with Wi-Fi. This spec covers how they get their Wi-Fi details over Bluetooth.
Cooking goes through the maker's cloud, and no cooking command is given here.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (not tried by this project) |

The cooker needs 2.4 GHz Wi-Fi and an account in the vendor app.

## Pairing

Not known. The setup has a step that links the cooker to an account.

## Protocol Summary

Service `fd39ffff-cf50-4c7c-b1c9-86bc3ecf271c` on newer appliances, seen after connecting. Each characteristic has a user description that names its endpoint,
such as `prov-scan`. The messages are protobuf and follow the Espressif setup scheme.

See `device-specs/devices/instant-pot-wifi-setup.yaml` for the full spec.

## How sure are we?

The service number and the kinds of message are clear in the vendor's app. The field numbers are in the spec too.
The app finds a cooker by a name pattern that comes from its server, so we do not know what a cooker advertises. Nobody has tried the setup.

## References

- [Instant Pot Smart WiFi manual](https://instantpot.com/wp-content/uploads/2020/05/Smart-Wifi-6-Quart-English-Full-Manual-2020-05-12-INTERACTIVE.pdf)
