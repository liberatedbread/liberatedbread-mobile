# SpaNET SmartLINK V3 spa

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi/LAN (MQTT)
> **Manufacturer**: SpaNET
> **Manufacturer Status**: Active

## Overview

SpaNET documents a local way to run its spas: the V3 Wi-Fi module connects to your own
MQTT broker. You can read the water temperature, set the target, and run pumps, blower
and lights. Home Assistant finds it by itself.

Machine-readable spec: `device-specs/devices/spanet-spa.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | plaintext |
| Confidence | medium |

!!! warning
    Commands heat water and start pumps. Check the temperature before anyone gets
    in.

1. Join the module to the home network with the SmartLINK app.
2. Update the module to the latest firmware.
3. Open the MQTT settings in the app and enter mqtt://<address>:<port>, a user name and
   a password.
4. Subscribe to spanet/# on the broker.

## Topics

All topics start with `spanet/<id>/`, where the id is the MAC address without
colons. Note the slash at the end of most of them.

| Topic | Carries |
|-------|---------|
| `water/temperature/state/` | Water temperature, °C |
| `water/set/state/`, `water/set/control/` | Target temperature, °C |
| `mode/state/`, `mode/control/` | Normal, Economy, Away or Weekend |
| `pump/<n>/state/`, `pump/<n>/control/` | One pump |
| `blower/state/`, `blower/control/` | The blower |
| `status/`, `controller_fault/` | Status and faults |

## How sure are we?

- **Well supported:** the broker setup and the topic names, from the maker's own page.
- **Read from screenshots:** the accepted values, such as Normal, Economy, Away and Weekend. The page says to read the `homeassistant/…/config` messages for the exact ones. Do that.
- **Less sure:** the Bluetooth setup commands. They come from the app, and the meaning of two of them is a good guess.
- Older modules (V1, V2) are cloud only and not covered.

## References

- [V3 SmartLINK MQTT setup](https://spanet.com.au/v3-wifi-mqtt/): The maker's MQTT page.
- [SmartLINK app
  manual](https://spanet.com.au/wp-content/uploads/2025/01/SmartLink-App-User-Manual-V3V2.pdf):
  App manual for SmartLINK V3 and V2 modules.
