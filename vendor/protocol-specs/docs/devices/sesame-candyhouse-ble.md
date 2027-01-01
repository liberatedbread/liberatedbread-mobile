# SESAME (CANDY HOUSE) BLE Locks

> **Status**: Spec Available (unverified) — active; vendor publishes the protocol
> **Protocol**: BLE
> **Manufacturer**: CANDY HOUSE
> **Manufacturer Status**: Active

## Overview

SESAME locks by CANDY HOUSE are developer-friendly: the vendor publishes the full SesameOS3 BLE protocol and open SDKs, and the vendor app runs on the same SDK. Full local lock/unlock/history works with no cloud once the per-device secret is held.

## Protocol Summary

Service 0xFD81; write commands **without response** to 16860002-…, notify on 16860003-…. 20-byte segments. Lock/unlock application requests are `[52 00]` / `[53 00]` when using an empty history tag: the second byte is the tag length, so the bare item code is incomplete. History request `[04 01]` peeks at the oldest record without deleting it; deletion is a separate explicit operation with the returned record ID. Mechanical-status target `0x8000` means unavailable, and battery raw units are 2 mV. Crypto: SECP256R1 ECDH at registration → device_secret; AES-CMAC session token; AES-CCM payloads with the single byte `0x00` as additional authenticated data and a separate little-endian counter for each direction. The login response carries the lock's clock; a client more than about 3 s away from it sends a Time-update, but the clock does not decide whether login succeeds. SESAME 3 and SESAME 4 are SesameOS2 devices with a different session protocol, which this spec does not describe.

These application bytes are documentation, not executable characteristic commands: the request must be encrypted with the login token, carry its four-byte CCM tag, and then be segmented. The spec deliberately has no entity bindings because the generic consumer lacks that CCM/session/segment transform. It does not invent a ciphertext vector without a complete published token/nonce/counter tuple.

See `device-specs/devices/sesame-candyhouse-ble.yaml` for the full machine-readable spec.

## References

- <https://github.com/CANDY-HOUSE/API_document/blob/master/docs/en/SesameOS3/bluetooth.md>
- <https://github.com/homy-newfs8/libsesame3bt-core>
- <https://docs.candyhouse.co/>
