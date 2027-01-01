# Tesla vehicle — local BLE command interface

> **Status**: Research (untested — no vehicle contacted)
> **Protocol**: BLE (Tesla Vehicle Command Protocol)
> **Manufacturer**: Tesla, Inc.
> **Manufacturer Status**: Active

## Overview

A Tesla car exposes a local BLE command interface for when the phone has no
cloud path. It is documented by Tesla's own open-source `vehicle-command`
library. This is the **vehicle** interface, distinct from the Tesla Wall
Connector spec and from the Tesla **energy** Wi-Fi provisioning characteristics
(`11110001/2/3-877a-…`), which are a different device. The machine-readable spec
is
[`tesla-vehicle-ble.yaml`](https://github.com/…/device-specs/devices/tesla-vehicle-ble.yaml).

## Protocol summary

- **Service** `00000211-b2d1-43f0-9b88-960cebf8b91e`: write `…0212`,
  notify/indicate `…0213`, protocol version `…0214`.
- **Identity**: the car advertises a VIN-derived local name and the vehicle
  service.
- **Transport**: length-prefixed protobuf `RoutableMessage` chunks, reassembled.
- **Control**: every command is a signed protobuf message. A client enrols a
  NIST P-256 public key on the car (by tapping an NFC key-card or confirming on
  a paired phone), then runs a per-domain session handshake (reads SessionInfo,
  derives a shared key by ECDH) and signs each command (AES-GCM with an
  anti-replay counter and the car's clock). No cloud is required once a key is
  enrolled.

Because commands are signed protobuf, no entities are bound; `protocol_details`
documents the handshake and points at Tesla's reference implementation.

## Safety

This controls a car — unlock, climate, charging, trunk/frunk, and remote
drive-enable on supported commands. Every actuation is advanced; enrolling a key
grants standing control, so guard the private key.

## How sure are we?

- **Reported**: the GATT layout, the transport and the signing handshake, from
  Tesla's published `vehicle-command` library and protobuf definitions.
- **Fuzzy / unknown**: exact advertised-name digest parameters across model
  years, per-version command-set differences, and whether any read-only status
  is available without an enrolled key.

## References

- teslamotors/vehicle-command (Tesla's open-source library)
