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
a Bluetooth capture. No way to give a lock a new key without the old service is known.

The facts come from one Go program from 2016. This project has not tried them on a lock.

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
| Confidence | low (one public source; not replayed) |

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
| `26397326-157c-4364-acad-e7441b43e3fc` | Read a number that is new for each connection |
| `562e4701-c08e-4547-a7b0-908823260df3` | Write messages |
| `1a53e107-58f7-47e5-a919-acc9e05a908b` | Read the answer |
| `c2bea3d2-ae33-4e9f-abee-e05377f8623f` | Probably the state of the lock |

1. Read the number.
2. Write `50`, two random bytes, `14`, the HMAC-SHA1 of the number with the access key,
   and a checksum. Wait two seconds and read the answer.
3. Take 14 random bytes. Set the sixth to 1 to lock or 0 to unlock, and add a checksum.
4. Encrypt those 16 bytes with AES-CBC, the access key and an IV of zeros.
5. Write `1C`, the same two random bytes, `10`, the encrypted bytes and a checksum.

Both checksums are CRC-16/ARC, high byte first. The spec has test vectors.

## References

- [lockitron.go](https://gist.github.com/pbnjay/a2c6100f87d0e4c8fb0a629f67e2c856)
- Background: `research-notes/lockitron-bolt.md`
