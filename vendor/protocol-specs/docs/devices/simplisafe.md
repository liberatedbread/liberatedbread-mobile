# SimpliSafe outdoor camera and base station

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth LE, for setup
> **Manufacturer**: SimpliSafe
> **Manufacturer Status**: Active

## Overview

A home alarm. The app talks over Bluetooth to a battery camera and to the base station. Arming
goes through the maker's cloud.

Machine-readable spec: `device-specs/devices/simplisafe.yaml`. Where this page and the spec
disagree, the spec wins.

## Identifying it

While the camera is being added, look for one of four services: `222ebca8-3bbe-49b7-a583-2ba22342d100`,
`…d200`, `…d300` or `…d400`. They are versions 2 to 5 of its setup protocol. The base station uses short
service numbers that are not safe to match on alone. It also sends manufacturer data under company number 1713.

## Initial Setup

Plug in the base station and follow the SimpliSafe app.

## How sure are we?

**Supported by a source**: the services and what the characteristics are for, from the app.

**Maybe**:

- The camera is probably the outdoor one. The app uses only an internal name.
- The camera messages are JSON. Setup needs a token from the maker's cloud. The key exchange of version 5
  and the base station messages were not decoded.
