# EyezOn EnvisaLink

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi/Ethernet, TCP 4025 (the TPI), text frames
> **Manufacturer**: Envisacor Technologies (EyezOn)
> **Manufacturer Status**: Active

## Overview

A wired-Ethernet board that enrols on a DSC or Honeywell/Vista alarm panel's
keypad bus and exposes a local **Third Party Interface (TPI)** on TCP 4025. One
board runs one of three firmware personalities (DSC, Vista, UNO), chosen on the
EyezOn portal; the wire dialect follows the firmware. The contract is in
[`eyezon-envisalink.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/eyezon-envisalink.yaml).

The vendor Android app contains no local protocol at all — it logs in to the
EyezOn cloud and opens a WebView of the portal. The local path is documented only
by EyezOn's TPI PDFs and the open `pyenvisalink` client.

!!! warning "This is a security alarm"

    Arming, disarming and keypad emulation change a live intrusion system. Never
    forward raw keystrokes from untrusted input: arbitrary keys can drive a DSC
    panel into installer mode, which needs a power-cycle to clear.

## Find it and connect

No multicast discovery. The board answers to the NetBIOS name `ENVISALINK`
(DUO: `duo`) or a typed IP. The TPI serves **one** client at a time on TCP 4025.
From EVL4 fw 1.0.102 it refuses off-subnet clients while the factory web password
is still in use — set a password of 4+ characters to lift that.

## The two dialects

**DSC** (TPI v1.08): `<3-digit command><data><2-hex checksum>CRLF`. The checksum
is the 8-bit sum of the command+data characters as two uppercase hex digits. Log
in with `005<password>`; the board greets with `5053CD`. Arm away `030<part>`,
disarm `040<part><code>`. Poll `000` at least every ~30 s or the board reboots.

**Honeywell / Vista** (TPI v1.03): `^CC,DATA$` out, `%CC,DATA$` in, no checksum.
Arming is keypad emulation via `^03,<part>,<keys>$`. Split received bytes on `$`,
not on line endings.

**UNO** adds direct `^08`/`^09` arm and `^12` disarm commands — community-sourced
only, marked a hypothesis in the spec.

## The 20-minute watchdog

The board reboots after 20 minutes with no EnvisAlerts cloud contact unless a
local client keeps polling (`000` / `^00,$`). This matters most once you block
its internet access: keep the poll running.

## How sure are we?

- **Well supported:** the DSC and Vista framing, checksums, login and full
  command/event tables — vendor TPI documents, implemented independently by
  pyenvisalink with mock servers. The DSC checksum is reproduced in
  [`tests/test_eyezon_envisalink_spec.py`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/tests/test_eyezon_envisalink_spec.py).
- **Fuzzy:** whether current firmware still matches the 2017 documents; whether
  Vista `%01`/`%02` are reliable (pyenvisalink prefers the alpha text).
- **Not known / UNO:** the UNO dialect has no vendor document; whether the DUO
  has a TPI; the off-cloud password-reset path.

## References

- [pyenvisalink](https://github.com/Cinntax/pyenvisalink)
- [envisalink_new (Home Assistant)](https://github.com/tnewman/envisalink_new)
