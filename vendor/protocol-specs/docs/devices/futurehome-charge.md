# Futurehome Charge (EV charger)

> **Status**: Identify-only, untested against hardware
> **Protocol**: BLE (GATT) for config; OCPP 1.6-J for operation
> **Manufacturer**: Futurehome
> **Manufacturer Status**: Active

## Overview

A wall-box EV charger, configured over BLE (Wi-Fi provisioning, OCPP back-end
settings, LED) and then running **OCPP 1.6-J** to a charging back end over the
network. Notably, the app lets the user point it at **any** OCPP server, not only
Futurehome's — so a self-hosted OCPP server on the LAN is possible. The contract is
in
[`futurehome-charge.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/futurehome-charge.yaml).

This entry is **identify-only**: the BLE channel needs an encrypted bond and the
characteristic value layouts were not recovered, so no control/charge sequence is
given.

!!! warning "Mains EV charging equipment"

    Its settings govern high-current delivery to a vehicle. Work only on your own
    charger and follow the electrical and vehicle safety requirements.

## Recognise it

Advertises the local name **`Futurehome Charge`**. Its vendor characteristics share
the base `1c6bXXXX-1ae3-4e0a-88d1-dcadc8ce941d`:

| `XXXX` | Service |
|---|---|
| `0010` | OCPP back-end settings |
| `0020` | Wi-Fi provisioning |
| `0030` | LED |
| `0040` | EVSE (charging) |
| `0050` | (role not established) |
| `0070` | OTA / firmware |

Standard Device Information plus vendor extras at `0061`–`0065`, and Nordic/mcumgr
SMP security characteristics (`8d53dc1d-…`, `da2e7828-…`) — an encrypted bond is
required.

## How sure are we?

- **Recovered:** the GATT service map, the SMP/DIS characteristics, and that
  operation is OCPP 1.6-J to any server — from the app.
- **Not established:** every characteristic value encoding (including the EVSE
  charging service at `0040`), and the bonding/encryption scheme. Because the
  encrypted bond and payloads aren't recovered, no BLE control is given and the
  entry stays identify-only.
- **Fuzzy:** the role of service `0050` and the advertised service UUID.
