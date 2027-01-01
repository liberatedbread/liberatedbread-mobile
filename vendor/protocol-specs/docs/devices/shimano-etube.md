# Shimano E-Tube (Di2 / STEPS)

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth LE
> **Manufacturer**: Shimano
> **Manufacturer Status**: Active

## Overview

Electronic shifting and e-bike drive units with a wireless unit. Some also offer the standard
cycling services.

Machine-readable spec: `device-specs/devices/shimano-etube.yaml`. Where this page and the spec
disagree, the spec wins.

## Identifying it

The advertisement has the bicycle information service `000018ef-5348-494d-414e-4f5f424c4500` and
manufacturer data under company number 1098. The app treats devices with
`000018ee-…` or `000018e2-…` as ones it cannot use.

## Initial Setup

Register the wireless unit in the app and enter its 6-digit passkey.

## How sure are we?

**Supported by a source**: the service list, from the app, and the passkey, from the E-TUBE PROJECT manual.

**Maybe**:

- Whether the passkey is a Bluetooth one or is checked by the app is not known.
