# BLE-MIDI (reference)

> **Status**: Reference
> **Protocol**: BLE
> **Manufacturer**: MIDI Association (open standard)
> **Manufacturer Status**: Active

## Overview

The standard way for keyboards, controllers and MIDI adapters to send notes over Bluetooth.
This page is about the standard, not one product. These use it and have no spec of their own:

- CME WIDI Master, WIDI Jack, WIDI Uhost and WIDI Bud Pro
- KORG nanoKEY Studio, nanoKONTROL Studio and microKEY Air
- Roland GO:PIANO88 (GO-88PX), which advertises as `GO-88PX MIDI`

Their editors, group settings and firmware updates are private to each maker.

## Initial Setup

None beyond connecting. Some products want pairing first. Roland says to connect the GO:PIANO88
from its app and not from the phone's Bluetooth settings.

## Protocol Summary

Service `03b80e5a-ede8-4b33-a751-6ce34ec4c700`, characteristic
`7772e5db-3868-4112-a1a9-f2669d106bf3`. Subscribe to listen and write to play.

A packet is a header byte, a time byte, and a MIDI message. The time is 13 bits in ms: six in
the header and seven in the time byte. `80 80 90 3c 40` plays middle C on channel 1 at 0 ms.
More messages can follow in the same packet, each with a time byte.

See `device-specs/devices/ble-midi.yaml` for the full spec.
