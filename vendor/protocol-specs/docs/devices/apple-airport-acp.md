# Apple AirPort Extreme / Time Capsule / Express (ACP)

> **Status**: Spec Available (unverified)
> **Protocol**: LAN (Bonjour `_airport._tcp`, ACP on TCP 5009)
> **Manufacturer**: Apple
> **Manufacturer Status**: Unsupported. Apple discontinued the line in April 2018.

## Overview

Apple's AirPort base stations are the AirPort Extreme, the AirPort Time
Capsule (an Extreme with a built-in disk) and the AirPort Express. They are
managed with ACP on TCP 5009, a protocol Apple never published. This spec
lets any client
read a base station's status, change its settings and restart it, all
locally. Four open-source implementations are the sources:
[node-acp](https://github.com/samuelthomas2774/node-acp) (TypeScript, with
SRP), [airpyrt-tools](https://github.com/x56/airpyrt-tools) (Python,
archived), `stellar-aria/ha-airport` (Python, run on an AirPort Express
A1264 with firmware 7.8.1) and `jackhumphries/airport-utility` (Swift and
Python, tested by its author on seven models). This project has not run
the protocol on hardware itself.

> **Security**: legacy ACP puts the admin password into every request header
> in an easily reversed form. Authenticate with SRP, which also encrypts the
> session, and keep "setup over WAN" (property `waNM`) off so port 5009 cannot
> be reached from the internet. The base station still accepts legacy
> requests, and no setting that refuses them is known, so the client has to
> insist on SRP. The encrypted session has no message authentication, and the
> Bonjour data shows the MACs, network name and firmware to anyone on the LAN.
>
> **Caution**: writing a property, even through the same path that renames
> the unit, can change Wi-Fi, WAN or DHCP settings and drop every device on
> the network, including the client that made the write. Read and save a
> value before you change it.

## Hardware

| Property | Value |
|----------|-------|
| Models | AirPort Extreme (802.11n, 802.11ac), AirPort Time Capsule, AirPort Express 802.11n. The 802.11g units (`syAP` 3 and 102) have no known SRP support and use a legacy login this spec only outlines |
| Product id (`syAP`) | Express: 102, 107 (A1264), 115. Time Capsule: 106, 109, 113, 116, 119 (802.11ac). Extreme: 3, 104, 105, 108, 114, 117, 120 (802.11ac) |
| Newest firmware in Apple's catalogue | 7.9.1 (119, 120), 5.7 (3), 6.3 (102), 7.8.1 (all others) |
| Radio | Wi-Fi access point and router; Ethernet WAN/LAN |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No. The spec manages a unit that already has a base station password |
| Method | `wired`: discover, connect to TCP 5009, then authenticate |
| Discovery | Bonjour `_airport._tcp.local.`. The TXT data arrives as one entry (seen in a published A1264 record; `raM2`, `raCh` and `rCh2` can be missing), `waMA=<mac>,raMA=…,raM2=…,raNm=…,raCh=…,rCh2=…,raSt=…,raNA=…,syFl=…,syAP=…,syVs=…,srcv=…,bjSd=…` |
| Credentials | The base station password (user name is always `admin` for SRP) |
| Passphrase protection | not_applicable |
| Confidence | medium (community code, not run here) |

First-time setup of a factory-fresh unit is out of scope. The sources do not
cover it.

**Factory reset**: these are the 802.11n and 802.11ac procedures from Apple's
archived support article. The reset button is recessed, so press it with a
pen tip.

- *Soft reset*: with the unit powered, hold the button about 1 s. The status
  light flashes amber. For the next five minutes the password is cleared and
  access control is off, so you can set a new password. If nothing is
  changed, the old settings come back.
- *Hard reset*: with the unit powered, hold the button about 5 s, until the
  light flashes amber rapidly. The unit becomes unconfigured, but it keeps
  the last configuration so you can restore it.
- *Factory default*: unplug the unit, hold the button while you plug it back
  in, and keep holding for about 6 s. This erases the saved configurations
  and profiles. Apple ties this procedure to firmware 7.9.1 on the 802.11ac
  models.

After a hard or factory-default reset the base station password is `public`,
the unit gets its address by DHCP, and its name and network name are "base
station" and "Apple Network" plus the last six digits of its MAC address.

None of these resets erases a Time Capsule's disk or an attached USB disk.

**Rebinding to a new network**: nothing to redo. A base station that acts as
the router normally keeps its address. One that is bridged behind another router gets
a new address by DHCP, and a client finds it again through Bonjour.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: the base station password, proved again on every connection. Nothing is issued, and changing the password revokes every client |
| Security mode | `app_layer` (SRP-6a, or the legacy password key) |
| Bonding | `none` |
| PIN source | `user_chosen` |
| Confidence | medium |

## Protocol Summary

Every message starts with a 128-byte big-endian header:

| Offset | Length | Field |
|--------|--------|-------|
| 0 | 4 | Magic `acpp` |
| 4 | 4 | Version, `0x00030001` (`0x00030000` and `0x00000001` are also accepted by parsers) |
| 8 | 4 | Header checksum: Adler-32 of the header with this field zeroed |
| 12 | 4 | Body checksum: Adler-32 of the body (1 when there is no body or it is streamed) |
| 16 | 4 | Body size, or -1 for no declared length: nothing follows, or elements are streamed up to the end marker |
| 20 | 4 | Flags (4 on get-property and authenticate, 0 elsewhere, 5 in replies; meaning unknown) |
| 24 | 4 | Unused, 0 |
| 28 | 4 | Command id |
| 32 | 4 | Error code |
| 36 | 12 | Zero |
| 48 | 32 | Key field |
| 80 | 48 | Zero |

### Commands

| Id | Name | Use |
|----|------|-----|
| `0x14` | GET_PROPERTY | Read properties |
| `0x15` | SET_PROPERTY | Write properties; writing `acRB` = 0 reboots |
| `0x18` | MONITOR | Start a stream of pushed status frames |
| `0x19` | RPC | Named functions, each with a plist of inputs |
| `0x1A` | AUTHENTICATE | SRP exchange |
| `0x1B` | GET_FEATURES | Feature plist; needs no password |
| `0x17` | Legacy key exchange | Unauthenticated Diffie-Hellman exchange on the 802.11g units; outlined only |
| `0x01`, `0x03`, `0x05`, `0x06`, `0x16` | Echo, flashing, perform | Not covered here |
| `0x04`, `0x1E` | Unnamed; a legacy reboot that no client sends | Not used |

An A1264 on firmware 7.8.1 closes the connection after replying to a set, so
reconnect and log in again after each write. After a reboot request it may
hang up without replying, which counts as success; it is back in about a
minute.

**Properties** have four-character names, such as `syNm` (name), `syVs`
(firmware), `syAP` (product id), `syUT` (uptime), `raNm` (Wi-Fi network),
`waIP` (WAN address) and `logm` (log). Each property travels as an element:
the name, 4 bytes of flags, a 4-byte size, then the value. A read sends each
wanted name with a 4-byte zero value. The reply lists the elements and ends
with a marker of all zeros (`00000000 00000000 00000004 00000000`). If an
element has flag bit 0 set, its value is an error code instead, for example
-10 when the property is not available. Structured values, and the bodies of
AUTHENTICATE, GET_FEATURES, MONITOR and RPC, use Apple's compact `CFB0`
plist format.

Never read `FlSu`: it hangs the reply on firmware 7.8.1. `dirf` takes about
9 seconds. Writing `raNm`, `raSt`, `laIP`, `laSM`, `waIP` or `raWM` can cut
off access to the unit.

**Authentication**:

- *Legacy*: the key field holds the password, NUL-padded to 32 bytes and
  XORed with a fixed keystream. Byte *i* of the keystream is
  `((i + 0x55) & 0xFF) ^ static_key[i % 16]`. AUTHENTICATE and GET_FEATURES
  always send the keystream itself, which is the result for an empty
  password.
- *SRP*: SRP-6a with SHA-1 and the 1536-bit group, as user `admin`. Stage 1
  sends `{state: 1, username: admin}` and gets back the salt, `B`, `g` and
  `N`. Stage 3 sends `{iv, publicKey: A, state: 3, response: M1}` and gets
  back `{response: M2, iv}`. The session key is 40 bytes,
  `SHA1(S || 00000000) || SHA1(S || 00000001)`; the spec gives every formula.
  The implementations disagree on zero-padding in a case that affects about
  1.3% of logins, so retry once before reporting a wrong password. After
  the login, both directions use AES-128-CTR.
  Each direction's key is PBKDF2-HMAC-SHA1 of the SRP key with its own fixed
  salt (5 iterations for client to server, 7 for server to client), and its
  starting counter is that side's IV. The key field is then zero.

Firmware flashing exists (`0x03`, `0x05` and `0x06`, or the properties
`fuup` and `fust` on newer units). Community projects can also decrypt
firmware images. This spec deliberately leaves both out.

`tests/test_apple_airport_acp_spec.py` rebuilds every example message in
the spec from these rules, using an invented password. That includes the
Adler-32 checksums, the legacy key and an example of the PBKDF2 session-key
derivation. The rules were also checked against node-acp's unit-test
vectors and ha-airport's SRP vectors and handshake capture.

See `device-specs/devices/apple-airport-acp.yaml` for the full spec.

## Tools Used

- Source reading of node-acp, airpyrt-tools, ha-airport and
  airport-utility; a standard-library Python
  transcription of the framing rules

## References

- [samuelthomas2774/node-acp](https://github.com/samuelthomas2774/node-acp)
- [x56/airpyrt-tools](https://github.com/x56/airpyrt-tools)
- [Apple Support: How to reset your AirPort base station](https://support.apple.com/102330)
- [Apple QA1312: Bonjour service types (retired)](https://developer.apple.com/library/mac/qa/qa1312/_index.html)
- [9to5Mac: AirPort discontinued, how to reset (2018)](https://9to5mac.com/2018/04/26/how-to-reset-airport-base-station/)

## Contributors

- Initial spec from public community sources
