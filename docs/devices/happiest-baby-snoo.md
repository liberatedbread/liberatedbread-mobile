# Happiest Baby SNOO and Scale

> **Status**: Spec Available (untested)
> **Protocol**: BLE (scale), Wi-Fi setup (SNOO)
> **Manufacturer**: Happiest Baby

## Overview

The baby scale sends its weight over Bluetooth. The SNOO bassinet is different: it
needs the Happiest Baby cloud, and we found no local control.

## Initial Setup

For the scale, look for the name `HBI_Scale`, connect and subscribe.

**Factory reset**: not recorded.

## Protocol Summary

Live weight comes on `76790004-3903-11ec-8d3d-0242ac130003`: four bytes of time,
then two bytes of weight in grams, low byte first. The weight can be negative. Write `01` to
`68100002-27d6-11ec-9621-0242ac130002` for tare.

`68100003` sets the clock, `68100004` erases the stored weights, and `68100005` is the
serial number. Battery and firmware version are in the usual Bluetooth services.

In setup mode the SNOO has its own Wi-Fi and answers at
`http://192.168.100.1:8080/status`.

## How sure are we?

- **Read in the app's code**: weight in grams, status bits, tare, clock, history and the SNOO setup address.
- **Unknown**: what `d20a0004` is for, and the Bluetooth messages of the newer bassinet.

## References

- [SNOO user guide](https://cdn.shopify.com/s/files/1/1407/3324/files/SNOO_User_Guide.pdf?v=1768300880)

See `device-specs/devices/happiest-baby-snoo.yaml` for the full spec.
