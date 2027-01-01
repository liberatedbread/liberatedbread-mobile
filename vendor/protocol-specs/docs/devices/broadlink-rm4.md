# Broadlink RM4 Universal Remotes

> **Status**: Spec Available (untested)
> **Protocol**: WiFi (UDP port 80, AES encrypted)
> **Manufacturer**: Hangzhou BroadLink Technology
> **Manufacturer Status**: Active

## Overview

Small boxes that learn and replay infrared codes: RM4 mini, RM4C mini, RM4S, RM4
TV mate, RM4C mate. The RM4 pro and RM4C pro also handle 315 and 433 MHz radio.
The box gives each client its own key over the home network, so no account and
no cloud are needed. The vendor app does need both.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, 2.4 GHz Wi-Fi only |
| Method | One packet on the box's own network, or the vendor app |
| Setup network | `BroadlinkProv` |
| Passphrase protection | plaintext (older exchange) |
| Confidence | medium |

**Reset**: hold the button about 5 seconds for AP Setup (intermittent flash), or
about 10 seconds for Smart Setup (fast flash). Whether this clears client keys
and the lock flag is not known.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes, over the network, nothing to press |
| Security mode | `app_layer` |
| Bonding | `required` |
| Confidence | medium |

Send command `0x65` under the default key. The reply carries a client id and a
key for everything after that. Several clients can be paired at once.

**The vendor app locks every box it adds.** A locked box may ignore broadcasts
and may refuse new clients. Clear "lock device" in the app first, or write the
lock flag to 0 with a key you already hold.

## Protocol Summary

A 56-byte header, then an AES-128-CBC payload with a fixed IV. Two checksums:
start at `0xBEAF`, add every byte, keep 16 bits. One covers the plain payload,
the other the finished packet. `tests/test_broadlink_rm4_spec.py` rebuilds two
worked packets.

An RM4 payload is length (2 bytes), command (4 bytes), data, all little-endian.

| Command | Use |
|---------|-----|
| `0x01` | Name and lock flag |
| `0x02` | Send a code |
| `0x03`, `0x04` | Learn infrared, fetch the code |
| `0x19`, `0x1a`, `0x1e` | Radio: find the frequency, check, cancel |
| `0x1b` | Radio: learn |
| `0x24` | Temperature and humidity, with the sensor cable |

## How sure are we?

**Well supported.** Header, checksums, cipher, discovery and pairing. The vendor
app's native code and python-broadlink agree.

**Maybe.**

- The RM4 payloads come from python-broadlink alone.
- The length of one infrared tick: its code says 32.84 µs, its notes about 30.5.
  This matters only when building codes from timings.
- The plain Wi-Fi setup packet. Newer firmware may want an encrypted exchange
  that is not documented.
- What a locked box does when a new client tries to pair.
- Restarts without the cloud on firmware 53 and later, and the two-minute ping
  that prevents them.

## References

- [python-broadlink](https://github.com/mjg59/python-broadlink)
- [RM4 mini manual (PDF)](https://www.ibroadlink.com/filedownload/76379)
- [RM4 pro manual (PDF)](https://www.ibroadlink.com/filedownload/76383)
