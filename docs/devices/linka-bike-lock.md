# LINKA and LEO bike locks

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: LINKA (Velasso)
> **Manufacturer Status**: Active

## Overview

A lock on the bike's frame that closes through the back wheel. Status comes in the clear. Commands
are encrypted with a key that the maker's server gives to the owner.

!!! warning "Moving bolt"
    Do not lock while the bike can roll.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `cloud_account` |
| Confidence | medium |

**Factory reset**: In the maker's app, as the owner: open the lock's settings and choose to restore factory settings. Keep the phone on until it is done.

## Pairing

Pairing required: Unknown. Security mode: `app_layer`. Each command is encrypted with the key. The lock says in its context message whether it also wants a Bluetooth bond: odd version numbers mean yes.

## Protocol Summary

| UUID | Name | Properties |
|------|------|-----------|
| `d31e0470-416b-499b-95aa-5db239a0bfbe` | Lock | service |
| `d31e0003-416b-499b-95aa-5db239a0bfbe` | To the lock | write |
| `d31e0002-416b-499b-95aa-5db239a0bfbe` | From the lock | notify |
| `d31e0014-416b-499b-95aa-5db239a0bfbe` | Log | notify |
| `4424d2f5-9f9c-4e4a-a8a0-bf2d9bf545b8` | Battery voltage | read |

### Sending a command

1. Connect, listen on `d31e0002`, and keep the version and counter from the context message.
2. Put `00 00` (unlock) or `01 00` (lock) in a 16-byte block with its check.
3. Encrypt it with AES-CBC. The IV is the address reversed, the counter and zeros.
4. Wrap it in the 20-byte message and write it to `d31e0003`.

The app counts on the lock to answer 6 (done) or 7 (refused).

Newer locks also put their battery, bolt state and counter in the advertisement, so the state can
be read without connecting.

See `device-specs/devices/linka-bike-lock.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: the lock's service, its status layout and the message form
- **Maybe**: that status can be read without the key: the app reads it in the clear
- **Maybe**: which status byte is the better battery figure
- **Unknown**: The company number in the advertisement.
- **Unknown**: Which older locks do not send their state in the advertisement.
- **Not tested**: none of this was run on a device by this project.

## References

- [How to lock and unlock LINKA](https://support.linkalock.com/hc/en-us/articles/15917205589524-How-to-lock-and-unlock-LINKA)
- [Understanding LED colors](https://support.linkalock.com/hc/en-us/articles/15917051288724-Understanding-LED-colors)
