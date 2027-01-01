# Homematic IP (via CCU3 / RaspberryMatic / HCU)

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi/LAN — CCU XML-RPC/JSON-RPC, or HCU WebSocket
> **Manufacturer**: eQ-3 (Homematic IP)
> **Manufacturer Status**: Active

## Overview

Homematic IP actuators (such as the HMIP-PS/PSM switching plug) are 868 MHz radio
devices — nothing talks to the plug directly over IP. You reach them through a
hub. The contract is in
[`homematic-ip.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/homematic-ip.yaml).

Three hub paths:

1. **CCU3 / RaspberryMatic / OpenCCU** — XML-RPC and JSON-RPC on the LAN. The most
   open path.
2. **Cloud Access Point (HMIP-HAP)** — a plain-TCP link (port 9292) to the eQ-3
   cloud with encrypted bodies; **no local control**.
3. **Home Control Unit (HCU1)** — a local WebSocket API once developer mode is on.

This spec documents the two **local** paths.

!!! warning "Unauthenticated by default, and it switches mains"

    A stock CCU answers its plaintext XML-RPC (2001/2010) and JSON-RPC to anyone on
    the LAN unless you enable the firewall and authentication. Switching a plug
    drives a mains relay (possibly heating). Enable auth; keep it on a trusted
    network.

## Control via a CCU

HmIP devices are addressed by **SGTIN**, channels appended as `<SGTIN>:<index>`.
Switch an HMIP-PS/PSM plug with XML-RPC `setValue("<SGTIN>:3", "STATE", true)` on
the **HmIP** interface — TCP **2010** (plaintext) or **42010** (TLS). Ports:
2001/42001 is classic BidCos-RF (a different radio); use 2010/42010 for Homematic
IP.

## Control via the HCU

Connect WSS to `hcu1-<serial>.local:9001`. Enable developer mode (permanent),
mint a token on port 6969 (confirmed on the device), then send JSON messages
carrying `authtoken` + `plugin-id`. `setSwitchState` with `channelIndex 1`
switches the plug — note the HCU uses channel index **1**, not the CCU's `:3`.

## How sure are we?

- **Well supported:** the CCU interface ports, `setValue`/`STATE` and SGTIN
  addressing — many open clients (hahomematic, pmatic) use them.
- **Fuzzy:** the exact HCU token-activation handshake on port 6969; whether the HCU
  also exposes a CCU-style XML-RPC interface.
- **Not locally controllable:** a cloud-only Access Point install. The referenced
  capture is an HmIP plug behind an Access Point — Homematic IP radio, not classic
  BidCoS.

## References

- [hahomematic](https://github.com/danielperna84/hahomematic)
- [pmatic](https://github.com/LarsMichelsen/pmatic)
