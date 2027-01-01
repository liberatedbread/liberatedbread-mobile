# Evolve electric skateboards

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: Evolve Skateboards
> **Manufacturer Status**: Active

## Overview

Evolve boards talk to an app over Bluetooth. This page only lists the UUIDs that we found in the app. It can help someone to start, but it gives no readings yet.

!!! warning "A wrong message can move the board"
    Test only with the wheels off the ground and nobody on it.

## Hardware

| Property | Value |
|---|---|
| Radio | Bluetooth LE |
| Advertised service | `07f30001-2864-41b5-b8c6-02081f7bfa46`, `bab70001-a0dc-4b70-896c-41ee5c796fec` |

## Initial Setup

| Property | Value |
|---|---|
| Setup required | No |
| Method | `ble_direct` |
| Passphrase protection | not_applicable |
| Confidence | low |

No account or login was seen on the Bluetooth side.

1. Turn off the remote, then turn on the board.
2. Connect and list the services.

**Factory reset**: No reset steps were found.

**New phone or network**: Nothing ties the device to one phone as far as we know.

## Pairing

Not known.

## Protocol Summary

UUIDs in the app:

- `07f30001-2864-41b5-b8c6-02081f7bfa46`
- `07f30031-2864-41b5-b8c6-02081f7bfa46`
- `07f30041-2864-41b5-b8c6-02081f7bfa46`
- `07f300a1-2864-41b5-b8c6-02081f7bfa46`
- `07f300c1-2864-41b5-b8c6-02081f7bfa46`
- `bab70001-a0dc-4b70-896c-41ee5c796fec`
- `bab70031-a0dc-4b70-896c-41ee5c796fec`

See `device-specs/devices/evolve-skateboards.yaml` for every field.

## How sure are we?

Well supported:

- The UUIDs are in the app.

Maybes:

- Which are services and which are characteristics.
- Which model uses which.

Still unknown:

- The role of each UUID.
- The message format. The Hadean has its own check value.
- The scan names.

## References

No public page about this protocol was found in the research.
