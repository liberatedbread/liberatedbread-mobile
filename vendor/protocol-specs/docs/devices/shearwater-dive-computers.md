# Shearwater Dive Computers

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Shearwater Research
> **Manufacturer Status**: Active

## Overview

Reads the model, serial number, firmware and dive log of the Perdix, Teric, Petrel 2 and 3,
NERD 2, Peregrine and Tern. The Predator and first Petrel and NERD use Bluetooth Classic.

For copying the logbook only. Do not plan or run a dive from data read this way. Setting the
clock and updating firmware are left out on purpose.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Confidence | medium (from open-source clients, not tried) |

Start Bluetooth from the dive computer's menu each time, then connect.

## Pairing

None over BLE.

## Protocol Summary

Service `fe25c237-0ece-443c-b0aa-e02033e7029d`, one characteristic for both directions.

A request is `ff 01`, payload length + 1, `00` and the payload, escaped and ended with `c0`
(SLIP). Each piece of up to 20 bytes starts with the number of pieces and its own number.
Asking for the model is `01 00 ff 01 04 00 22 80 60 c0`.

The log is read in blocks: first a list of dives, then each dive, compressed. The steps are in
the spec. The Perdix 3 has its own service and a longer header.

See `device-specs/devices/shearwater-dive-computers.yaml` for the full spec.
