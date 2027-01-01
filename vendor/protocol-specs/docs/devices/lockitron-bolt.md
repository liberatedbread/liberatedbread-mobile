# Lockitron Bolt

> **Status**: Spec Available (untested). Needs the old access key
> **Protocol**: BLE
> **Manufacturer**: Apigy (later Chamberlain)
> **Manufacturer Status**: Shutdown

## Overview

A motorised deadbolt from 2015. The Lockitron service ended on 17 June 2020. The lock
itself never asks a server: a client proves that it knows the access key and sends an
encrypted command.

So this helps owners who still have their access key, in the old app's data, a backup or
a Bluetooth capture. The myQ account's device data also has an access-key field for a
lock. Whether myQ still lists Bolts or fills that field is not verified. The myQ app can
add a lock, but only with its server's help, so no offline way to give a lock a new key is
known.

The facts come from a Go program from 2016 and from static analysis of the myQ app for
Android (5.312.0), which agree on the protocol. This project has not tried them on a lock.

Machine-readable spec: `device-specs/devices/lockitron-bolt.yaml`. Where this page and
the spec disagree, the spec wins.

!!! warning "Keep the key as safe as a house key"
    Whoever has it can open the door, and the lock gets no more security fixes.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, with a key from the time when the service still ran |
| Method | `ble_direct` |
| Passphrase protection | not_applicable (no network) |
| Confidence | low (two sources; not replayed) |

**Factory reset**: unknown. Do not reset a lock whose key you still have.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `app_layer`: HMAC-SHA1 proof, then AES-CBC |
| Bonding | `none` |

## Protocol Summary

Service `a1a51a18-7b77-47d2-91db-34a48dcd3de9`:

| Characteristic | Use |
|----------------|-----|
| `26397326-157c-4364-acad-e7441b43e3fc` | Before the proof: read a number that is new for each connection. After it: the state of the lock |
| `562e4701-c08e-4547-a7b0-908823260df3` | Write messages |
| `1a53e107-58f7-47e5-a919-acc9e05a908b` | Read the answer |
| `c2bea3d2-ae33-4e9f-abee-e05377f8623f` | Notifications that the myQ app turns on first; content unknown |

1. Turn on notifications on `c2bea3d2-...` (the myQ app does, the 2016 program does not),
   then read the number.
2. Write `50`, two random bytes, `14`, the HMAC-SHA1 of the number with the access key in
   lower case, and a checksum. Wait two seconds and read the answer. If its first byte is
   `51`, the key was accepted.
3. Take 14 random bytes. Set the sixth to 1 to lock or 0 to unlock, and add a checksum.
4. Encrypt those 16 bytes with AES-128-CBC, the access key and an IV of zeros. The myQ app
   uses the first 16 characters of the key with capitals unchanged. No lock has settled
   what is right for a longer key.
5. Write `1C`, two random bytes, `10`, the encrypted bytes and a checksum. The 2016 program
   repeats the two bytes of step 2, and the myQ app draws new ones.

The state has at least two bytes. If the low two bits of the second byte equal 1, the lock
is locked. The myQ app shows anything else as unlocked.

A second service, `0d08ecec-99f7-48c5-ab62-ee2ec52d48b8`, carries encrypted requests that
the myQ server makes: adding a lock, keypad PINs, the locking direction and the auto-lock
timer. It is not decoded.

Both checksums are CRC-16/ARC, high byte first. The spec has test vectors.

## References

- [lockitron.go](https://gist.github.com/pbnjay/a2c6100f87d0e4c8fb0a629f67e2c856)
- Background: `research-notes/lockitron-bolt.md`
