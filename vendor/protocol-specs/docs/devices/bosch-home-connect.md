# Bosch / Siemens Home Connect Appliances

> **Status**: Identify-only, source-derived, untested
> **Protocol**: Wi-Fi, WebSocket
> **Manufacturer**: BSH (active)

## Overview

Dishwashers, washers, ovens, hoods, coffee machines and more that use the Home Connect app. Each serves a WebSocket on the home network. A local client can read and control it with no cloud, once it has the appliance's key and feature list from the owner's account.

The spec is identify-only because every appliance needs its own key and feature list.

The machine-readable spec is [`bosch-home-connect.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/bosch-home-connect.yaml).

## Initial setup and pairing

| Property | Value |
|---|---|
| Setup required | Yes, the Home Connect app and one sign-in to fetch the key |
| Found by | mDNS `_homeconnect._tcp.local.`, or a host name like `Bosch-Dishwasher-…` |
| Credentials | A key for each appliance, and an IV for some |
| Confidence | Medium |

**Factory reset**: a network reset is in the appliance's own menu. Whether it changes the
key is not known.

## Safety

Starting a program can heat an oven or run water. Leave the appliance's own remote-start
permission in charge.

## Two ways to connect

| Port | Protection |
|---|---|
| 443 | `wss://<host>/homeconnect`, TLS 1.2 with a pre-shared key. Cipher `ECDHE-PSK-CHACHA20-POLY1305`, identity `HCCOM_Local_App` |
| 80 | `ws://<host>/homeconnect`, each message encrypted with AES-256-CBC and tagged. Used when the account gives an IV |

For port 80, both keys come from the appliance key: HMAC-SHA256 of `ENC` and of `MAC`. Each
tag covers the IV, a direction byte, the last tag and the message. The spec has the padding
rule and a test sample.

## Messages

JSON with `sID`, `msgID`, `resource`, `version`, `action` and `data`.

1. The appliance sends `POST /ei/initialValues`. Answer it.
2. `GET /ci/services`.
3. `GET /iz/info`, or `/ci/authentication` and `/ci/info` on older ones.
4. `NOTIFY /ei/deviceReady`.
5. `GET /ro/allMandatoryValues`. Changes then arrive by themselves.

Values have a number, the `uid`. Its meaning is in the appliance's feature file and differs
between models.

| Write | Effect |
|---|---|
| `POST /ro/values` | Change a setting |
| `POST /ro/selectedProgram` | Choose a program |
| `POST /ro/activeProgram` | Start a program |

## How sure are we?

**Well supported**: both connections, the start of a session and reading values. Two open
clients do it, and owners use them.

**Maybe**:

- The mDNS name. It is in the vendor app and was not seen on a network.
- Writes. They are in the open clients, but what an appliance accepts depends on the model.
- What a network reset does to the key.

## References

- [hcpy, maintained fork](https://github.com/hcpy2-0/hcpy)
- [hcpy, original](https://github.com/osresearch/hcpy)
- [Trammell Hudson's write-up](https://trmm.net/homeconnect/)
