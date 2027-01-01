# Motiv Ring

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Low Energy
> **Manufacturer**: Motiv
> **Manufacturer Status**: Shutdown

## Overview

A ring that records steps, heart rate and sleep. Sales stopped in 2020 and the account
servers are gone, so the official app cannot sign in. The Bluetooth session itself needs no
server, and this page describes it. Nobody has tried it on a ring yet.

Machine-readable spec: `device-specs/devices/motiv-ring.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No network to join. Connect as below |
| Method | `ble_direct` |
| Passphrase protection | not_applicable (no network) |
| Confidence | low (app code and manual) |

1. Put the ring on its charger near the phone or computer. The light is red while it
   charges and green when full.
2. Connect, subscribe, and send hello, get versions and connected (mode 2, pair).

Do not pair in the phone's Bluetooth settings. The manual says so.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Unknown |
| Bonding | Unknown |
| Unpairing | The manual uses the app, which no longer works |

## Protocol Summary

| Service | Use |
|---------|-----|
| `0000fe54-0000-1000-8000-00805f9b34fb` | Found in the advertisement. Use it to recognise the ring |
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | The session. Write to `6e400002`, listen on `6e400003` |
| `0000180f-0000-1000-8000-00805f9b34fb` | Battery percent |
| `00001530-1212-efde-1523-785feabcd123` | Firmware update |

Each message starts with a 16-bit number, little-endian. There is no length and no
checksum. A reply has the same number with the top bit set.

| Step | Sender | Number |
|------|--------|--------|
| Hello, with the time | Client | `7000` |
| Get versions | Client | `7001` |
| Connected | Client | `7003` |
| Bytes waiting | Ring | `7023`, answer `F023` |
| Chunk starts | Ring | `7019`, answer `F019` |
| Chunk data | Ring | `701A`, answer `F01A` only to ask again |
| Chunk complete | Client | `701B` |
| All done | Ring | `7008` |
| Disconnect | Client | `7004` |

Chunks hold records: type, length, a CRC-16 and the data. Steps, heart rate and sleep are
known. Save a chunk before you confirm it, because the ring may then delete it.

## How sure are we?

**Well supported** (read from the app's code): the services, message numbers and lengths,
the order of the session, the record checksum, and the steps, heart rate and sleep records.

**Maybe:**

- Whether a ring tied to an old account accepts a new client.
- What message `7034` does.
- The unit of the restlessness value and of the measurement settings.

## References

- [Motiv Ring user manual](https://mymotiv.com/static/assets/the-motiv-ring-users-manual.pdf)
