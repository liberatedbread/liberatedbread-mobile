# Genie Aladdin Connect

> **Status**: Identify-only (untested)
> **Protocol**: BLE for setup, then cloud
> **Manufacturer**: Genie

## Overview

A Wi-Fi controller for garage doors. Bluetooth is only for the Wi-Fi setup. The
door itself is moved through the Genie cloud.

## Initial Setup

Use the Aladdin Connect app.

**Factory reset**: not recorded.

## Protocol Summary

The controller shows a name that starts with `CICO`. After connecting, use the service
`aabb`.
Setup messages are JSON text, for example `{"scan":1}` written to `1aa1`. Newer
units encrypt the Wi-Fi password with ChaCha20-Poly1305. The key is the shared
secret of an ECDH exchange on P-256. Older units take the password as plain JSON.

## How sure are we?

- **Read in the app's code**: name, service, setup messages and encryption.
- **Unknown**: if the service is in the scan data. We found no local door command.

## References

- [Home Assistant: Aladdin Connect](https://www.home-assistant.io/integrations/aladdin_connect/)

See `device-specs/devices/genie-aladdin-connect.yaml` for the full spec.
