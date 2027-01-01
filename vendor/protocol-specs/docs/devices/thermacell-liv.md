# Thermacell LIV hub

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi (cloud) and BLE setup
> **Manufacturer**: Thermacell
> **Manufacturer Status**: Active

## Overview

The LIV hub switches outdoor repellers. It works through the cloud, and no local way in
is known. This page records what the setup looks like.

Machine-readable spec: `device-specs/devices/thermacell-liv.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | device_encrypted |
| Confidence | low |

!!! warning
    The repellers heat and release an insecticide. Follow the label.

1. Use the vendor app. The code on the hub holds the setup secret.

**Factory reset**: hold the hub's power button. After five purple flashes keep holding for about 20 seconds more, and
let go at the blue flash.

## How sure are we?

- **Well supported:** the setup method, from the app.
- **Maybe:** the PROV_ name. It is the default of the kit.
- **Not known:** any local control. The app has the code for Espressif's local control
  (`_esp_local_ctrl._tcp`), but so does every app made with this kit. Version 1 hubs use another cloud and are not covered.

## References

- [thermacell_liv](https://github.com/joyfulhouse/thermacell_liv): Home Assistant
  integration through the cloud.
