# Anker SOLIX power stations (Bluetooth)

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Anker
> **Manufacturer Status**: Active

## Overview

Portable power stations and home batteries from Anker. They report battery level, power in and
out, and temperature over Bluetooth, with no account.

Turning an outlet off cuts power to what is plugged in. Do not rely on this for medical equipment.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised number | `0000ff09-0000-1000-8000-00805f9b34fb` |
| Account | Not needed for the listed models |
| Confidence | medium (not tried by this project) |

Close the Anker app and connect. The client then sends five messages to agree on a key.

## Pairing

No Bluetooth pairing. The key exchange (P-256, then AES-128-CBC) is done on every connection.

## Protocol Summary

Write to `8c850002-0302-41c5-b46e-cf057c562025` and listen on
`8c850003-0302-41c5-b46e-cf057c562025`.

| Part | Bytes |
|---|---|
| Start | `ff 09` |
| Length | 2, low byte first |
| Pattern | 3 |
| Command | 2 |
| Parameters | key, length, value |
| Check | XOR of everything before |

| Command | Code |
|---|---|
| AC outlets | `404a` |
| DC outlets | `404b` |
| Light | `404f` |
| Read state | `4040` |

Each model puts its readings under other keys. The spec has a map for eleven models.

See `device-specs/devices/anker-solix-ble.yaml` for the full spec.

## How sure are we?

The library is in daily use and its test packets fit the packet rules. The maps of rare models
have fewer users behind them. Anker Prime chargers use another handshake that we did not work out.

## References

- [SolixBLE](https://github.com/flip-dots/SolixBLE)
- [HaSolixBLE](https://github.com/flip-dots/HaSolixBLE)
