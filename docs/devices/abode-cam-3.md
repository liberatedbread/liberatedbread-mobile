# Abode Cam 3

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Abode Systems
> **Manufacturer Status**: Active

## Overview

A Wi-Fi camera for the Abode alarm system. Bluetooth only puts it on Wi-Fi. Video goes through the
Abode cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Advertised name | `AbodeCam3` |
| Confidence | medium (not tried by this project) |

Setup needs a key from an Abode account, so it does not work without the cloud. The Wi-Fi password
is sent as plain text over Bluetooth.

## Pairing

None was found.

## Protocol Summary

Write one message to `0000ab01-0000-1000-8000-00805f9b34fb`: `HL`, `01 00 00 10`, body length (16
bits, low byte first), then network name, password and account key. Each text has one length byte
in front.

See `device-specs/devices/abode-cam-3.yaml` for the full spec.

## How sure are we?

The message layout is clear in the vendor's app. The service number and any answer from the camera
are not known. No local video was found.

## References

- [Home Assistant Abode integration](https://www.home-assistant.io/integrations/abode/)
