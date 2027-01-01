# Futurehome Smarthub

> **Status**: Spec Available, untested against hardware
> **Protocol**: Local MQTT (FIMP), plaintext TCP 1884
> **Manufacturer**: Futurehome
> **Manufacturer Status**: Active

## Overview

A Zigbee/Z-Wave hub that speaks **FIMP** (Futurehome IoT Messaging Protocol) over
MQTT. The hub can expose a **local** MQTT listener so a client subscribes and
publishes the same FIMP topics on the LAN, with no cloud — once it is turned on.
The contract is in
[`futurehome-smarthub.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/futurehome-smarthub.yaml).

!!! caution "Plaintext broker"

    The local broker is plaintext TCP on 1884 with a username/password. Anyone on
    the LAN who can reach it can control every paired device. Keep the hub on a
    trusted network.

## Connect

1. Enable the local MQTT listener and note its username/password (app / Thingsplex
   settings — this step currently goes through the cloud).
2. Connect an MQTT client to `tcp://<hub-ip>:1884`.
3. Fetch the whole site model with a **vinculum** request:
   publish `cmd.pd7.request` (a `get`) to `pt:j1/mt:cmd/rt:app/rn:vinculum/ad:1`;
   the reply on `…/mt:rsp/…` lists every room, device and service.

## Control

Topics look like
`pt:j1/mt:cmd/rt:dev/rn:<adapter>/ad:1/sv:<service>/ad:<address>`. Publish a FIMP
envelope, e.g. turn a switch on:

```json
{"serv":"out_bin_switch","type":"cmd.binary.set","val_t":"bool","val":true,
 "src":"my-client","ver":"1","ctime":"2027-01-01T12:00:00Z","uid":"<uuid>"}
```

Take the `adapter` and `address` from the site model. Watch everything with
`pt:j1/mt:evt/#`.

## How sure are we?

- **Documented:** the topic structure, the message envelope, the service catalogue
  and the vinculum site model — from Futurehome's published FIMP docs.
- **Fuzzy:** whether the local broker port is fixed at 1884; how credentials are
  provisioned; whether individual topics are access-gated per client; whether the
  listener can be enabled fully offline.

## References

- [Futurehome FIMP API](https://github.com/futurehomeno/fimp-api)
