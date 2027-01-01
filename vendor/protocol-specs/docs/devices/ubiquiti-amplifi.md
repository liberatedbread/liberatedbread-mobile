# AmpliFi mesh routers

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Ubiquiti
> **Manufacturer Status**: Active

## Overview

AmpliFi routers talk to their app over Bluetooth. The channel carries everything from
the first setup to reading the list of connected devices. This spec shows how to
recognise each model and how the packets are built.

It is not enough to write a full client yet: the contents of most messages are not
worked out. For reading connected devices, use the web page of the router.

Machine-readable spec: `device-specs/devices/ubiquiti-amplifi.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | device_encrypted |
| Confidence | low |

1. Plug the router in and wait until it shows that it is ready.
2. Connect to a device with one of the "new" services.
3. Subscribe to d587c47f and exchange keys.
4. Send the first configuration.

## Packets

Each packet is `length (2 bytes, high first)` and an encrypted box. Inside are a
sequence number, a protocol number and the data. The nonce is the sequence number
followed by 22 zero bytes. Writes go out in pieces of 40 bytes.

The first packets use one key that is the same in every app. Then both sides agree on a new key. The
spec has the steps.

## Web page

Log in at `/login.php`, take a token from `/info.php`, and post it to `/info-async.php` to get the
connected devices as JSON. The spec has the four requests.

## Commands

The spec lists the two service UUIDs of each model and the command numbers.

## How sure are we?

- **Well supported:** the UUIDs of each model, the packet layout and the command numbers. They come from the app.
- **Less sure:** the key exchange. Its steps are known, but no test values exist.
- **Advanced:** opcodes 5, 8, 9, 14, 18 and 23 change or erase router settings. Their numbers are known, but not the contents they take, so a full command cannot be built from this spec. Save the current settings first.
- **Not known:** the contents of most messages, and the Bluetooth service of the Alien.
- **From one open client:** login and device list on the web page of the HD, from firmware 3.4.2.

## References

- [hass-amplifi](https://github.com/puttyman/hass-amplifi): Reads connected devices from
  the web page of the router.
- [AmpliFi](https://amplifi.com/): Product page.
