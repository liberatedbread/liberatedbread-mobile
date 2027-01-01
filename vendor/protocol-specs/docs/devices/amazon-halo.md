# Amazon Halo bands

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Amazon
> **Manufacturer Status**: Shutdown

## Overview

The Halo Band and Halo View. Amazon closed the service in 2023. A client can find a band and read
its link version. The rest is encrypted.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Account | An Amazon account and a service that is closed |
| Ready to pair | White light in the charging clip |
| Confidence | low (not tried by this project) |

Put the band in the charging clip with the button facing out. Connect and turn on notifications.
The band should send a version packet.

## Pairing

The app pairs with the band. The method is not known.

## Protocol Summary

The service is `0000fe03-0000-1000-8000-00805f9b34fb`. All Alexa accessories use it, so check for
the Halo characteristics:

| Direction | Characteristic |
|---|---|
| To the band | `6dbd9367-21b7-4f44-b329-642380789937` |
| From the band | `527ae09c-00d6-4584-8d10-2e7c5e0ba65b` |

The first packet is 20 bytes and starts with `fe 03`. Later packets are encrypted.

See `device-specs/devices/amazon-halo.yaml` for the full spec.

## How sure are we?

The numbers and the packet headers come from the app. The advertised name is a guess. We did not
work out the key exchange, and no band was tried.

## References

- None recorded.
