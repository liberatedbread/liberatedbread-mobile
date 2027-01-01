# Toniebox 2 and Toniebox Lite (Bluetooth setup)

> **Status**: Identify-only (untested)
> **Protocol**: BLE
> **Manufacturer**: tonies
> **Manufacturer Status**: Active

## Overview

Audio players for children. This spec covers how the second generation shows itself over Bluetooth and how
it gets its Wi-Fi details. Playing goes through the figures and the maker's cloud.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `ble_provisioning` |
| Confidence | medium (not tried by this project) |

The box needs Wi-Fi and a setup ID from a tonies account.

## Pairing

Not known. During setup the box asks for a squeeze of an ear.

## Protocol Summary

Broadcast: company `0x0C8D`, then box ID (8), firmware (4), colour (1) and setup state (1).

| Service | Use |
|---|---|
| `a1470300-c016-4765-9269-5929b09040c7` | Name, firmware, box ID, presence |
| `a1470100-c016-4765-9269-5929b09040c7` | Join Wi-Fi |
| `a1470200-c016-4765-9269-5929b09040c7` | Look for networks |

Write the details, then `00` to `a1470102-…` to join. The setup ID comes from a tonies account.

See `device-specs/devices/toniebox-2.yaml` for the full spec.

## How sure are we?

The numbers, the broadcast and the states are clear in the vendor's app. The colour names and the form of
the network list are guesses. Without an account the setup will probably not finish.

## References

- [Toniebox setup](https://tonies.com/pages/setup)
