# Rokid Glasses

> **Status**: Identify-only (untested)
> **Protocol**: BLE, Bluetooth Classic, Wi-Fi Direct
> **Manufacturer**: Rokid
> **Manufacturer Status**: Active

## Overview

Smart glasses with a display, camera and microphones. This page explains how a
phone finds and reaches them. **The messages are not decoded**, so use Rokid's
SDK to write an app.

!!! note "Privacy"
    The advert carries the serial number. Anyone who can connect can
    read the account name.

## Setup and Pairing

An Android phone does this:

1. Find the service `00009100-0000-1000-8000-00805f9b34fb`.
2. Read `00009301-0000-1000-8000-00805f9b34fb`. It names a Bluetooth Classic service.
3. Open that service over RFCOMM and log in. The login is inside Rokid's closed library.

iPhones stay on BLE and use `9300` and `9201` to `9204`. They also use an Apple
accessory link.

The glasses stop advertising once a phone has connected.

## Protocol

Messages are lists of typed values. The type letters are known, but the bytes are
not. Photos and apps go over Wi-Fi Direct to an HTTP server on port 8848.
The spec lists its paths.

## How sure are we?

No glasses were used, and there is no recording. Everything comes from one
community project that studied one firmware build.

**Well supported:** the services and the order of steps. That project read them
from the firmware.

**Maybe:** whether other firmware works the same way.

**Not known:** the login, the message bytes and the advertised name.

## References

- [rokid-docs](https://github.com/buildwithfenna/rokid-docs)
- [Rokid: update the firmware](https://global.rokid.com/blogs/academy-glasses/3-5-update-firmware)
- [Spec file](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/rokid-glasses.yaml)
