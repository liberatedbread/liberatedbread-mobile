# Tapplock ONE / ONE+ fingerprint padlock

> **Status**: Identify-only, untested against hardware
> **Protocol**: BLE (GATT), Nordic UART Service
> **Manufacturer**: Tapplock
> **Manufacturer Status**: Unsupported

## Overview

A battery BLE fingerprint padlock. The app claims a lock to a Tapplock account
and the cloud mints an unlock key; the phone then unlocks over the Nordic UART
service. The on-lock fingerprint reader unlocks with no phone at all. The
contract is in
[`tapplock.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/tapplock.yaml).

This entry is **identify-only**: enough to recognise the lock, but the BLE command
envelope and cipher are not established, so no unlock path is given.

!!! danger "First-generation units are physically insecure"

    In 2018 Pen Test Partners showed the gen-1 Tapplock ONE unlock key was derived
    from the lock's **broadcast** BLE MAC, so any nearby phone could compute it and
    open the lock in seconds; the API also leaked account data. Tapplock shipped
    fixes, but treat any gen-1 unit as insecure. This spec documents no bypass.

## Recognise it

The lock advertises a name beginning `Tapplock`/`TappLock` and a Nordic UART
Service. Two NUS bases appear across generations:

- `6e400001-b5a3-f393-e0a9-e50e24dcca9e` (standard Nordic base)
- `6e400001-b080-f393-e0a9-e50e24dcca9e` (vendor base)

NUS is a generic serial transport — match the **name together with** the service,
never the NUS UUID alone. The broadcast MAC is not a secret.

## What is known

Command bytes go to the RX characteristic; replies notify on TX; the app uses an
MTU of 247. Known opcodes: `RANDOM=2`, `UNLOCK=6`, `VERIFY=8`,
`VERIFY_OFFLINE=41`. A standard Nordic legacy DFU service is also present.

## How sure are we?

- **Known:** the GATT/NUS layout, the MTU, the command opcode values, and the
  2018 vulnerability history — from the vendor app and public disclosures.
- **Not established:** the command frame layout, whether/how it is encrypted, and
  how the `RANDOM` challenge binds `UNLOCK`. Because of that, no unlock command is
  bound and this entry stays identify-only.
- **Fuzzy:** the generation boundaries and the exact app package id.

## References

- [Pen Test Partners: Tapplock (2018)](https://www.pentestpartners.com/security-blog/totally-pwning-the-tapplock-smart-lock/)
