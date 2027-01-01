# Tineco floor washers and vacuums

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Tineco
> **Manufacturer Status**: Active

## Overview

Tineco machines with an app use Bluetooth for setup and the cloud for the rest. This
page gives the names, the Bluetooth services and the setup message.

The name starts with `T_` and a product code. Setup is one JSON text with the network name, the
password and a one-time value from the vendor cloud, so it still needs the account. On the
service `0000e0ff` it is plain text. On `0000d0ff` it is encrypted, with a key that is the same in
every machine.

Machine-readable spec: `device-specs/devices/tineco-life.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Passphrase protection | plaintext |
| Confidence | low |

1. Use the vendor app.

## How sure are we?

- **Well supported:** the names, services, characteristics and the setup message, from the app.
- **Maybe:** that a machine advertises its service. The app searches by name only.
- **Maybe:** local control on the network. A library in the app can search on UDP multicast 224.0.0.200, port 39090. Whether any Tineco machine answers is not known.
