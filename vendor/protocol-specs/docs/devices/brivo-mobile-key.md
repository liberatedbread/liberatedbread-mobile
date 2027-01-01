# Brivo Mobile Pass (access-control BLE readers)

> **Status**: Identify-only, untested against hardware
> **Protocol**: BLE (GATT), per-vendor proprietary reader services
> **Manufacturer**: Brivo
> **Manufacturer Status**: Active

## Overview

Brivo Mobile Pass turns a phone into an access-control credential. It does not own
the readers — it presents a cloud-issued credential to third-party BLE readers
from **Wavelynx, HID (Origo/Seos), SALTO and Allegion (Schlage/ENGAGE)**, each over
that vendor's own encrypted exchange. The contract is in
[`brivo-mobile-key.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/brivo-mobile-key.yaml).

This entry is **identify-only**: it records which reader services the app scans
for, so a reader can be recognised. The credential exchanges are proprietary and
cloud-bound; nothing here opens a door.

!!! caution "Physical access control"

    Presenting a credential unlocks a door. Work only against readers on premises
    you control, in coordination with the building's access-control operator.

## Reader services

| Vendor | Service UUID |
|---|---|
| Wavelynx | `3420d81a-af2c-11e5-bf7f-feff819cdc9f` |
| HID Origo / Seos | `00009800-0000-1000-8000-00177a000002` |
| SALTO | `b6e60001-e2e3-bc82-4c72-929d0d29ca17` |
| Allegion / Schlage | short ids `3b01020011`, `3b01020022`, `3b01020023`, `3b0102003b` |

The Allegion `3b0102003b` is a vendor-literal identifier that does **not** expand
to a 128-bit UUID via the Bluetooth base. There is no common name prefix across
vendors, so match on the per-vendor service. The app caps a credential transfer at
200 bytes per operation.

## How sure are we?

- **Known:** the reader service UUIDs, the Allegion short ids, and the transfer
  cap — from the vendor app.
- **Not framed:** every reader-side credential exchange (HID Seos, SALTO, Wavelynx
  LEAF, Allegion) is proprietary; how the cloud credential maps onto each channel
  is unknown. That is why this stays identify-only.
- **Fuzzy:** the exact app package id and whether newer versions add reader
  families.
