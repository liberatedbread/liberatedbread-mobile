# Nokē Bluetooth Smart Padlock

> **Status**: Spec Available, untested against hardware
> **Protocol**: BLE (GATT), proprietary vendor service
> **Manufacturer**: Nokē (Fuz Designs; later Janus International)
> **Manufacturer Status**: Abandoned (consumer app delisted ~2018)

## Overview

A battery BLE padlock that is asleep and silent until you press its shackle,
which wakes it to advertise. The phone then connects and unlocks. There is no
unlock button in the app — the gesture is physical. The contract is in
[`noke-padlock.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/noke-padlock.yaml).

!!! warning "Physical security product, cloud-gated unlock"

    The per-lock AES key and the session responses are minted by the Nokē cloud.
    With the consumer backend gone, the official unlock route does not work.
    Offline keys issued while the service was alive can be cached and replayed by
    a client that stored them. Fingerprint/Morse backups, if set on the lock, are
    local and survive. The spec documents the protocol, not a bypass.

## GATT

| Role | UUID |
|---|---|
| Lock service | `1bc50001-0200-d29e-e511-446c609db825` |
| RX (phone → lock) | `1bc50002-…` (write) |
| TX (lock → phone) | `1bc50003-…` (notify) |
| STATE | `1bc50004-…` (read) |
| Nordic legacy DFU | `00001530-1212-efde-1523-785feabcd123` |

Match an advertised name containing `NOKE` or `FOB` **and** the vendor service.

## The session and unlock

1. Connect after a shackle press and send **session start** (command 1):
   `7E 08 01 00 00 00 00 <checksum>`, AES-encrypted to one 16-byte block.
2. The lock replies on TX with a 4-byte random nonce.
3. The client XORs it with its own 4-byte random to make the **session key**.
4. For every later command (unlock = 6, battery = 8, …) the session key is added
   into AES key bytes 5–8, and the framed packet `7E <len> <cmd> <data> <cksum>`
   is encrypted under the per-lock key (cloud-issued).

The checksum is the 8-bit sum of the bytes before it; the session-key XOR and
key-mixing are reproduced in
[`tests/test_noke_padlock_spec.py`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/tests/test_noke_padlock_spec.py).

Newer **ION-2** locks use a different "Phone Key" scheme (ECDSA P-256 in the
Android Keystore, provisioned from `router.smartentry.noke.com`); it is noted but
not framed here.

## How sure are we?

- **Well supported:** the GATT layout, the packet framing, the checksum and the
  XOR session-key handshake — read from the decompiled consumer app and
  consistent with the open Nokē SDK's described flow.
- **Fuzzy:** the AES block mode/IV and exactly how a cloud-minted key maps into
  the unlock frame; the modern Core-API packet-type constants differ from the
  older single-byte codes the archived app builds.
- **Not known:** whether an orphaned lock can be opened at all without cached
  offline keys; the fob's separate flow.

## References

- [Nokē Core API documentation](https://github.com/noke-inc/noke-core-api-documentation)
- [Nokē Mobile Library for Android](https://github.com/noke-inc/noke-mobile-library-android)
