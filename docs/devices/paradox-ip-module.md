# Paradox alarm panel (via IP150 / IP150+ / PCS module)

> **Status**: Identify-only (a documented protocol catalogue), untested against hardware
> **Protocol**: Wi-Fi/LAN, TCP 10000 (Neware-IP), AES-256-ECB frames
> **Manufacturer**: Paradox Security Systems
> **Manufacturer Status**: Active

## Overview

The IP150 / IP150+ / IP100 / PCS modules put a Paradox MG, SP or EVO alarm panel
on the LAN. A client connects to the module's software port (default TCP 10000)
and exchanges AES-encrypted **Neware-IP (NEIP)** frames. The module logs into the
panel itself, so a replacement client needs only the **module password** (default
`paradox`) and a **panel user code** — not the panel PC/installer password a
serial client would need. The contract is in
[`paradox-ip-module.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/paradox-ip-module.yaml).

!!! warning "This is an intrusion alarm"

    Arm, disarm, bypass, PGM and panic change a live security system. Disarm needs
    a user code; treat the frames and their logs as credential-bearing. The module
    serves **one** Neware session at a time — always send the disconnect frame
    (`FF`) on exit.

## Find it

Broadcast the ASCII probe `paradoxip?` to UDP 10000. Each reply is one
`key=value&…` record: `sitename`, `type`, `ip`, `portweb`, `portne` (the Neware
port), `sn`, `mac`, `ver`, `dhcp`. Drop replies whose `type` contains `HD` (those
are cameras).

## Connect

1. TCP to `portne` (default 10000).
2. **F0/0** — connect to the module. Payload is the module password; the frame is
   AES-encrypted under a key made from that password (padded to 32 bytes with
   `0xEE`). The reply returns a **16-byte session key** used for the rest of the
   connection.
3. **F0/3** — connect to the panel, with a user code (packed BCD).
4. Keep-alive with **F2**; disconnect with **FF**.

## The frame

16-byte header, little-endian fields, payload padded with `0xEE` to a multiple of
16, AES-256-ECB. No frame CRC (TCP carries integrity). Panel commands ride inside
`CM 0x00` passthrough frames:

- **MG/SP**: fixed 37-byte frames, byte 36 = the 8-bit sum of bytes 0–35. Action
  at byte 3 (full arm 4, stay 1, sleep 3, disarm 5), target index at byte 4. The
  checksum is reproduced in
  [`tests/test_paradox_ip_module_spec.py`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/tests/test_paradox_ip_module_spec.py).
- **EVO**: variable-length frames, one nibble per area (arm 2, stay 3, instant 4,
  force 5, disarm 6), trailing sum checksum.

## How sure are we?

- **Well supported:** transport, discovery probe, framing, the AES-256-ECB
  envelope, the login/session sequence and the NEIP command table, and the MG/SP
  and EVO action codes — all in the unobfuscated vendor app and agreeing
  byte-for-byte with the independent PAI project.
- **Fuzzy:** the F0/0 reply layout on the newest firmware; whether the "MQTT"
  firmware line still serves the direct Neware listener at all; the idle
  keep-alive period.
- **Not re-derived here:** the bit-level zone/area status-block layouts — use
  PAI's parsers.

## References

- [PAI (ParadoxAlarm Interface)](https://github.com/ParadoxAlarmInterface/pai)
