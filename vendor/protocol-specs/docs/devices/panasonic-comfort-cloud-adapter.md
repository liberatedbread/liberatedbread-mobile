# Panasonic air conditioner (Comfort Cloud setup)

> **Status**: Identify only (untested)
> **Protocol**: BLE
> **Manufacturer**: Panasonic
> **Manufacturer Status**: Active

## Overview

Panasonic air conditioners with a Wi-Fi adaptor. Bluetooth is used only to put the adaptor on Wi-Fi. Normal control goes through the Panasonic cloud. This entry lets an app name the device.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | Comfort Cloud app |
| Confidence | low |

**Factory reset**: Not found in our sources.

## Pairing

The sources do not show whether the device asks for a bond.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `0000fd49-0000-1000-8000-00805f9b34fb` | **Panasonic setup** | |
| `916a76cb-9a5f-a2b7-284a-860abac0a4f6` | Setup request | write |
| `6364ea06-3422-0da1-fe45-0fcf888d3f4c` | Setup answer | indicate |

The full machine-readable spec is `device-specs/devices/panasonic-comfort-cloud-adapter.yaml`.

## How sure are we?

**Well supported** (not run on hardware by us):

- The service, both characteristics and the company number, read from the app.

**Maybes**:

- That every match is an air conditioner.

**Not known**:

- The key exchange.
- The fields of the setup commands. Their names are in the spec.
- Whether any local control exists after setup.

## References

- [Add a unit to Comfort Cloud](https://www.panasonic.com/global/hvac-cc/products/comfort-cloud/how-to-set-up-comfort-cloud/add-your-unit-to-comfort-cloud-app-for-residential-network-adaptor.html)
- [panasonic_cc](https://github.com/sockless-coding/panasonic_cc)
- [python-panasonic-comfort-cloud](https://github.com/lostfields/python-panasonic-comfort-cloud)
