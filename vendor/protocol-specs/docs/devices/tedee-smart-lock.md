# tedee smart lock

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: tedee
> **Manufacturer Status**: Active

## Overview

tedee describes its lock's Bluetooth protocol in public. It is a small version of TLS
1.3 with simple commands inside. A client needs a certificate from the owner's account
before the lock will talk.

The [tedee Bridge](tedee-bridge.md) offers the same control over HTTP and is much easier
to use.

Machine-readable spec: `device-specs/devices/tedee-smart-lock.yaml`. Where this page and
the spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Passphrase protection | not_applicable |
| Confidence | medium |

!!! warning
    These commands unlock and open a door.

1. Add the lock in the tedee app.
2. Make a P-256 key pair and register the public key with the tedee API.
3. Download the certificate for this lock.
4. Connect, subscribe to 00000301 and 00000501, and send the hello to 00000401 within ten seconds.
5. Finish the handshake described in protocol_details.

**Factory reset**: take the lock off the cylinder and hold it button up. Hold the button until the LED turns red, then let go. Three red flashes confirm it.

## Commands inside the session

| Code | Does |
|------|------|
| `0x50` | Lock |
| `0x51` | Unlock |
| `0x52` | Pull the spring, which opens the door |
| `0x0c` | Read the battery |
| `0x71` | Set the signed date and time |

Notification `0xba` carries the lock state: 2 unlocked, 4 unlocking, 5 locking, 6
locked, 7 spring pulled.

## How sure are we?

- **Well supported:** UUIDs, handshake steps, command and result codes. They come from the maker's document, and open clients follow it.
- **Less sure:** whether current firmware adds commands or states. The document is from November 2021.
- **Not covered:** the cloud calls that issue the certificate. See the maker's API document.

## References

- [tedee lock BLE API](https://github.com/tedee-com/tedee-lock-ble-api-doc): The maker's
  protocol document.
- [tedee_ble](https://github.com/meltingice1337/tedee_ble): Open client for the BLE
  protocol.
- [tedee mobile SDK](https://github.com/tedee-com/tedee-mobile-sdk-android): The maker's
  Android library.
