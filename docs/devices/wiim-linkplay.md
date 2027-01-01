# WiiM and LinkPlay streamers

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (HTTPS)
> **Manufacturer**: LinkPlay
> **Manufacturer Status**: Active

## Overview

Network players with a web interface that the maker has published.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (not tried here) |

Join it to Wi-Fi once with the WiiM Home app. Hold Play/Pause for 3 seconds to start set-up.

## Pairing

None. Anyone on the network can control it.

## Protocol Summary

`https://<address>/httpapi.asp?command=…`

| Command | Effect |
|---|---|
| `getPlayerStatus` | State and volume, as JSON |
| `setPlayerCmd:vol:30` | Volume 30 |
| `setPlayerCmd:onepause` | Play or pause |
| `setPlayerCmd:switchmode:optical` | Choose an input |

## How sure are we?

- **Good:** All commands. The maker describes them.
- **Maybe:** The certificate is probably self-signed.
- **Maybe:** Speakers of other brands with a LinkPlay module probably take most commands, often over plain HTTP.
- **From the app:** the Bluetooth set-up characteristics in service `fea0`: write the country, write `01` to scan, read the network list and a public key in parts, then write the chosen network as JSON.
- **Not known:** how the login is encrypted with the public key.
- **Not known:** Which inputs and outputs each model has.
- **Not known:** Whether other brands' LinkPlay speakers take all commands.

See `device-specs/devices/wiim-linkplay.yaml` for the full spec.
