# Nura Nuraphone (original over-ear)

> **Status**: Spec Available (identify-only; untested here)
> **Protocol**: Bluetooth Classic RFCOMM/SPP, GAIA-derived framing and AES-128-GCM
> **Manufacturer**: Nura Operations Pty Ltd
> **Manufacturer Status**: Unsupported / discontinued brand

## Overview

The original over-ear Nuraphone can continue local control with an existing
16-byte device key, a Classic host bond and a fresh session nonce. The bounded
spec is [`nura-nuraphone.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/nura-nuraphone.yaml).
Its command set is limited to operations Jura labels **CONFIRMED on original
Nuraphone firmware 606**; those upstream results are not hardware verification
by this project.

Other Nura models are not covered. There are no audiometer/tone, capsense/fit,
destructive, other-model, firmware, DSP or unconfirmed commands. Button-setting,
temporary ANC and other `LIKELY` operations are also excluded. There is no claim
that a reset headset can enroll an arbitrary host-generated key, or that hearing
profiles/preferences are portable across reset, firmware or models.

The dedicated SPP/crypto handler is not implemented by this project's mobile
consumer, hence `integration: identify_only`. Static plaintext catalog entries
must not be written directly to RFCOMM: every application command is wrapped in
an authenticated session.

!!! warning "Hearing safety"
    Wrong opcodes caused sustained loud tones in upstream experiments. Perform
    first sound-changing tests attended, off-head with ear tips out and volume
    low. Stop if the headset makes a loud or unusual noise. An empty reply to a
    write is not proof that an unknown write was safe or implemented.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: existing owner key and Classic bond |
| Primary method | `bt_classic_pairing`, then fresh local challenge/session |
| Alternative | Owner-authenticated Nura backend relay to recover an existing key |
| Control profile | SPP `00001101-0000-1000-8000-00805f9b34fb`, normally channel 1 |
| Socket | Insecure RFCOMM control socket; ordinary headset bond still applies |
| Passphrase protection | `not_applicable`; store the device key in secure storage |
| Confidence | Medium from official docs/public clients; no project hardware run |

### Existing key (recommended)

1. Remove cables and wake the headset. In host Bluetooth settings select the
   Classic `nuraphone XXX` entry, not `nuraphone XXX [LE]`. The manual describes
   a two-minute discoverable window when the headset is woken cable-free.
2. Resolve SPP through SDP. Channel 1 is the reported usual value, not a universal
   replacement for SDP. Community clients report that dropping A2DP before
   opening control avoids a channel conflict; this was not reproduced here.
3. Supply exactly 16 existing owner-key bytes through secure storage and generate
   a fresh random 12-byte nonce. Neither value belongs in source or logs.
4. Complete challenge validation below. Only then issue battery/profile reads.
   Keep every sound-changing write attended and off-head.

Fresh key recovery is different. Reviewed clients relay an owner-authenticated
vendor-backend exchange with the headset and accept only a returned 16-byte key.
That is not a replacement backend or a fresh offline enrollment algorithm. No
current account/key-service success is asserted by this spec.

### Factory reset and rebinding

Official reset guidance says factory reset removes hearing profiles and restores
factory settings. It does **not** say whether the device key or every Classic
bond survives. Use the official app's factory-reset route only with that loss in
mind; this spec exposes no reset or pairing-list-clear opcode. Do not generate a
random replacement key and expect the headset to accept it.

The USB-A charging-cable “welcome back” procedure in the manual is a simpler
restart, not proof of the profile-erasing factory reset. Official guidance
specifically warns against factory reset when the problem is creating profiles.

A bonded host with a valid key rejoins without factory reset. Reconnect SPP,
generate a new nonce and repeat challenge validation. Never resume counters on a
socket that timed out.

## Pairing and host compatibility

| Property | Value |
|----------|-------|
| Pairing required | Yes, ordinary headset bond plus application key |
| Security mode | `just_works`; no universal application PIN |
| Bonding | Required for the normal headset path |
| Control socket | `secure: false` in reviewed clients, which is not “no bond” |
| One bond at a time | False; application session/client limits remain unknown |
| Confidence | Medium; public manual and upstream clients |

- **iOS/iPadOS CoreBluetooth:** incompatible with this Classic control surface;
  there is no RFCOMM API. The vendor/OpenNura BLE transport is outside this spec
  and is not claimed as a working MFi/iAP2 alternative.
- **macOS IOBluetooth:** reported compatible through OpenNura/Jura. A resident
  client is useful because opening control can interrupt A2DP.
- **Windows:** reported compatible through Nura-Windows/NuraLib upstream.

Official Android 4.5.4 normally stores its key and last-online value through
`EncryptedSharedPreferences` with an Android Keystore master key. Those secure
preferences are non-portable, not an owner export. A rare exception path can use
separate ordinary plaintext SharedPreferences; secure-storage deletion does not
clear that separate file, so a prior plaintext fallback may survive and remain
usable. Trigger frequency and deletion success are unknown. Prefer a reviewed
third-party export of your own key while provisioning is available rather than
relying on app-preference backup/restore.

Current OpenNura may persist keys/tokens in a mode-0600 JSON file instead of
Keychain-only storage; Nura-Windows uses JSON, and Jura uses one Keychain item.
Treat the plaintext fallback, all exports, configs and debug logs as secrets.

### Official Android offline gates

Static review of official Android 4.5.4 (build 1410) establishes three client-side
gates, not active-session timers or firmware leases:

- The server-set auth-token expiry controls whether offline mode is offered. It
  must be in the future, with a persisted user and the required auth fields.
- A new offline connection requires firmware 500 or later on the original
  Nuraphone, so firmware 606 passes. NuraLib publishes 1000 for this limit; that
  is the app's stored integer constant before decoding, which is doubled.
- A new offline connection requires `difference.inDays <= 30` from the stored
  last-online value. Integer day truncation means 30 days plus almost 24 hours is
  accepted; rejection starts at exactly `31 × 24 hours`. Future timestamps pass.

A missing stored key or last-online value also blocks an offline connection until
the app has connected online.

The last-online value is written after the server exchange and key write but
before headset challenge/GMAC authentication succeeds. It is not proof of a
successful online connection or authenticated headset session. No gate was
shown to disconnect an active session, and the reviewed third-party local-connect
path does not evaluate them. Token lifetime and any enforcement by the headset
firmware remain unknown.

Nura-Windows has a separate rule: it asks for re-provisioning after 30 days on
units the host has marked as NuraNow. That is client policy, is not
auto-detected, and does not gate its local-connect path.

On every online connection the official app takes both the key and the session
nonce from the server and overwrites its stored key. Only the Nura-Windows README
reports that the key stays the same across sessions; rotation is neither shown nor
ruled out, so re-verify an exported key after later online use.

## Protocol Summary

### GAIA framing

Normal frame:

```text
ff | 01 | flags | payload_length:u8 | vendor:u16be = 6872
   | raw_command:u16be | payload
```

The normal header is eight bytes. If flags contain `0x02`, the header is nine
bytes and payload length is a **big-endian uint16**. Vendor and raw command are
also big-endian. Preserve the raw command, then compare `raw_command & 0x1fff`;
`0x8000` is the acknowledgment bit. For example, raw `0x800a` becomes
authenticated-response command `0x000a`.

**There is no trailing CRC.** Buffer arbitrary RFCOMM splits/coalescing until the
selected header and declared payload are complete, and require exact frame
consumption. An appended generic GAIA checksum is a malformed trailing byte.

Transport commands include challenge `0x0002`, validation `0x0003`,
authenticated request `0x0006`, authenticated response `0x000a` after masking,
and headset indication `0x000e`. Only one encrypted request may be in flight.

### AES-128-GCM session

Construct a direct 16-byte initial counter block:

```text
nonce[0:12] || counter:u32be
```

Outbound starts at 1 with bit 31 clear; inbound starts at 1 with bit 31 set.
Only the low 31 bits increment. Reject overflow rather than wrapping into the
direction bit or reusing a counter. This value is **J0 itself**—do not pass the
16-byte value to an AES-GCM API as an arbitrary-length nonce and let it be hashed.

Authenticated packets use:

```text
ciphertext = AES-128-CTR(payload, starting at increment(J0))
tag        = AES_ECB(J0) XOR GHASH(empty_AAD, ciphertext)
packet     = tag[16] || ciphertext
```

This is tag-before-ciphertext, not the ciphertext-before-tag convention of many
APIs. Counter advancement is `1 + floor(plaintext_length / 16)`: a two-byte
payload advances once; 16- and 17-byte payloads each advance twice. On receive,
require a 16-byte tag and verify it in constant time **before** returning
plaintext or advancing the inbound counter. A tag mismatch invalidates the
session without advancing that counter.

For authenticated responses, first remove the outer GAIA status byte and require
zero. Decrypt the remaining tag/ciphertext, then remove one plaintext wrapper
byte. Only then decode the application payload with its exact length.

### Challenge and lifecycle

1. Send GAIA command `0x0002`; require zero status and a 16-byte challenge.
2. Compute the response GMAC as `AES_ECB(outbound_J0) XOR
   GHASH(challenge_as_AAD, empty_ciphertext)`, advancing outbound once.
3. Send command `0x0003` with `nonce[12] || response_gmac[16]`.
4. Compute the expected headset GMAC over the public 16-byte protocol phrase
   `4b796c6520697320617765736f6d6521` using inbound J0. Advance inbound once and
   require all 16 returned bytes to match. Failure rebuilds the session; do not
   continue just because the headset accepted our response.

Both counters are now 2, so the first application command starts there. The
spec's primitive battery vectors intentionally start with a fresh counter-1
context to make the algorithm independently testable, and also carry the actual
counter-2 request.

**Any response timeout, malformed frame, nonzero status, tag failure, counter
overflow or challenge mismatch drops the session.** Reconnect with a fresh nonce
and repeat challenge validation. A late response can otherwise be consumed by
the next command, shift the counters and make every later decrypt fail. The
observed upstream timeout was 20 seconds.

### Confirmed application commands

Plaintexts below are encrypted inside GAIA command `0x0006`; they are not raw
SPP writes. Existing profile ids are 0–7 in Jura's codec, but the manual says up
to three stored profiles, so never assume a slot is occupied or create one here.

| Operation | Plaintext request | Response / limits |
|-----------|-------------------|-------------------|
| Battery | `007f` | Exactly 11 bytes, big-endian fields below |
| Sleep timeout read | `006c` | uint16-BE seconds |
| Sleep timeout set (advanced) | `006d <seconds:u16be>` | Empty ack, read back; 65535 is upstream's effectively-disabled value |
| ANC read | `0049 <profile>` | Two flags: off `00 00`, ANC `01 00`, passthrough `00 01`; reject `01 01` |
| ANC set (advanced, off-head) | `0048 <profile> <anc> <social>` | Empty ack, read back; flags mutually exclusive |
| Immersion read | `004d <profile>` | Three raw bytes mapped through the level table |
| Immersion set (advanced, off-head) | `004c <profile> <drc> <lpf> <gain>` | Empty ack, read back; level table below |
| Personalisation read | `00b4` | One byte: 0 neutral, 1 personalised |
| Personalisation set (advanced, off-head) | `00b3 <0|1>` | Existing profile only; does not create personalisation |
| Generic-mode read | `0042` | Separate one-byte flag; do not merge with personalisation |
| Hearing signature read | `00b8 <profile>` | Exactly 101 bytes, 12 float32-BE dB values per ear |
| Active profile read | `0041` | One profile-id byte |
| Active profile set (advanced, off-head) | `001b <profile>` | Existing slot only, read back |
| Profile name read | `001a <profile>` | 33 bytes: valid flag + 32-byte UTF-8/NUL field; no rename |
| Button map read | `00b7 <profile>` | Six bytes on firmware >510; no setter |
| Cable state read | `0046` | Four raw bytes; no enum inferred |
| EU attenuation read | `0087` | Two raw bytes; no scale or setter inferred |

Battery offsets after removing the plaintext wrapper are:

| Offset | Type | Meaning |
|--------|------|---------|
| 0–1 | uint16 BE | Battery mV |
| 2 | uint8 | Raw battery level; not the percentage |
| 3 | uint8 | Percentage, 0–100 |
| 4 | uint8 | Raw charger state; no enum |
| 5–6 | uint16 BE | Charger mV |
| 7 | uint8 | Raw charger level |
| 8–9 | uint16 BE | NTC voltage in mV, **not temperature** |
| 10 | uint8 | Raw NTC level |

The synthetic response decodes to 4000 mV and 80%, with distinct raw level 85.
It is not a real headset measurement.

Immersion levels map to a DRC/LPF/gain triplet. The official
Android 4.5.4 app, NuraLib, OpenNura and Jura's Swift client carry this table.
Jura's Python codecs list other values at -2 (0, 6, 2), -1 (0, 5, 2), +1 (1, 3, 2)
and +3 (3, 1, 2). Jura's command registry records firmware-606 readback only at 0,
+2 and +4, where all sources agree, so read back after setting the other four:

| Level | DRC | LPF | Gain |
|-------|-----|-----|------|
| -2 | 0 | 4 | 0 |
| -1 | 0 | 4 | 1 |
| 0 | 0 | 4 | 2 |
| +1 | 1 | 2 | 2 |
| +2 | 2 | 2 | 2 |
| +3 | 3 | 0 | 2 |
| +4 | 4 | 0 | 2 |

The set request is `004c <profile_id> <drc> <lpf> <gain>`; the signed level
byte itself never goes on the wire.

The hearing signature is one valid byte, a four-byte presentation float, then
12 big-endian float32 dB points for each ear (101 bytes total). Require finite
floats. Exact frequencies are not established, and this is neither a clinical
hearing measurement nor an audiometer flow. Real profile data is excluded from
fixtures.

Jura reports that sleep timeout persists across reconnects on firmware 606. ANC
and immersion are per-profile. Official Android static review found local profile
selection and a local delete path without an offline gate. Their full UI/runtime
outcome was not exercised; profile deletion remains excluded from this spec.
Local reads and selection do not prove offline profile creation or a portable
preference export, but the evidence does not support a blanket claim that all
profile management fails offline.

## Independent vectors

`tests/test_nura_nuraphone_spec.py` uses only standard-library algorithms for
AES/GHASH, framing, counters, codecs and official-app gate predicates (plus the
repository's normal YAML/test runner). It reproduces:

- public synthetic battery request tag/ciphertext
  `fcee78399b12e5f2668823950f63cf37e6f9` and the complete 26-byte GAIA frame;
- the authenticated synthetic battery response and exact 11-byte decode;
- challenge response `23edf9463d826a54abc4f618f05e29d3` and headset validation
  `09411ff71fb357a1b1a70402fd9136d9`;
- the post-handshake counter-2 request;
- normal/extended, split/coalesced and malformed frames, tag tampering, counter
  overflow, timeout invalidation and malformed application payloads;
- token-expiry boundaries and exact offline-age acceptance through
  `31 × 24 hours - 1 microsecond`, with rejection at `31 × 24 hours`.

## References

- [Nura-Windows/NuraLib (pinned)](https://github.com/CallumCarmicheal/Nura-Windows/tree/184d9204dd52786658472889a669e63a6a061a93)
- [Jura firmware-606 protocol findings (pinned)](https://github.com/RohitJacob/jura_ai/blob/0cddae18533426d2dc5cb6fb3d074c9095f178d2/docs/PROTOCOL-FINDINGS.md)
- [Jura API registry/codecs (pinned)](https://github.com/RohitJacob/jura_ai/tree/0cddae18533426d2dc5cb6fb3d074c9095f178d2/api)
- [Nuraphone User Manual v2.0](https://cdn.nurasound.com/manuals/NuraPhone%20Manual_2.0_eng.pdf), verified during spec preparation
- [Official reset guidance](https://help.nurasound.com/en/nuraphone/Resetting-your-Nuraphone-6c9c), verified during spec preparation
