# Xiongmai cameras and recorders

> **Status**: Spec Available (untested)
> **Protocol**: LAN (DVRIP, TCP 34567)
> **Manufacturer**: Hangzhou Xiongmai (XM, JFTech)
> **Manufacturer Status**: Active

## Overview

The boards inside many unbranded cameras and recorders. They share one protocol on TCP port 34567.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired` |
| Confidence | medium (not tried here) |

Connect with a cable and sign in as `admin` with no password. Then set a password.

## Pairing

A user name and password. The password travels as a short hash without encryption.

## Protocol Summary

Each message is a 20-byte header and JSON:

`ff | 00 | 0 (2) | session (4) | sequence (4) | 0 (2) | message (2) | length (4) | JSON | 0a 00`

Numbers have the low byte first. Message 1000 signs in, 1006 keeps the connection open and 1020
asks for information. Result 100 means OK. To find devices, broadcast a header with message 1530
to UDP port 34569.

## How sure are we?

- **Good:** Header, sign-in and messages. They are in the maker's document and in a working client.
- **Maybe:** Newer models may ask for another sign-in.
- **Maybe:** Pictures with message 1560 do not work on all devices.
- **Not known:** How the app puts a camera on Wi-Fi.
- **Not known:** Which newer models refuse this sign-in.
- **Not known:** Factory reset.

See `device-specs/devices/xiongmai-dvrip-cameras.yaml` for the full spec.
