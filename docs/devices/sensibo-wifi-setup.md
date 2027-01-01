# Sensibo air conditioner controllers (Wi-Fi setup)

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi (HTTP), BLE
> **Manufacturer**: Sensibo
> **Manufacturer Status**: Active

## Overview

Boxes that control an air conditioner by infrared. This spec covers only how they join Wi-Fi. Control goes
through the maker's cloud; the Air Pro also works with HomeKit.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning`, `softap_http` |
| Confidence | medium (not tried by this project) |

Needs a 2.4 GHz network. WEP does not work. To use it, the device must also be added to an account.

## Pairing

None. The device belongs to a cloud account.

## Protocol Summary

In setup mode the light blinks once every 2 seconds. Join the network `Sensibo-XXXX`, open
the setup page (its address is in the spec) and enter the home Wi-Fi there.

To start over, press a paperclip in the hole on the side for 5 seconds with the power on.

See `device-specs/devices/sensibo-wifi-setup.yaml` for the full spec.

## How sure are we?

The setup page and the reset come from the vendor's help pages. The Bluetooth setup was seen in the app,
but its service number is not known.

## References

- [Manual Wi-Fi setup](https://support.sensibo.com/troubleshooting/manually-connect-to-wifi)
- [Light patterns](https://support.sensibo.com/troubleshooting/led-blinking-patterns)
- [Sensibo API](https://support.sensibo.com/api/)
