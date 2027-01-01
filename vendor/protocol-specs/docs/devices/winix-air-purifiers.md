# Winix air purifiers

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (cloud)
> **Manufacturer**: Winix
> **Manufacturer Status**: Active

## Overview

Air purifiers that are controlled through the maker's cloud. Only the set-up is local.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium (not tried here) |

Hold the Wi-Fi button for 3 to 5 seconds, then join `WINIX SMART`. Models like the C545 add a space and six characters to the name. AM90, XQ,
HR1000, NK105 and T1 use the name alone.

## Pairing

The app needs an account.

## Protocol Summary

No local messages are known. The app probably opens a plain socket to the purifier during set-up
and contains a fixed address, given in the spec.

## How sure are we?

- **Good:** Set-up steps and network name. The maker publishes them.
- **Maybe:** The set-up address and the socket are guesses from text in the app.
- **Not known:** The port and messages of the set-up.
- **Not known:** Whether a purifier opens any port on the home network.
- **Not known:** Factory reset.

See `device-specs/devices/winix-air-purifiers.yaml` for the full spec.
