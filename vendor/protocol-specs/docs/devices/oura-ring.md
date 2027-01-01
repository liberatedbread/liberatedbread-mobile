# Oura Ring Gen3 and Ring 4

> **Status**: Spec Available (identify-only; untested here)
> **Protocol**: BLE GATT with OS bonding and per-connection owner-key authentication
> **Manufacturer**: Oura Health Oy
> **Manufacturer Status**: Active

## Overview

Gen3 Heritage/Horizon and Ring 4 can provide battery, firmware, product and
capability information plus a raw history-event stream without an Oura account
once the owner has a valid 16-byte application key. The machine-readable spec is
[`oura-ring.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/oura-ring.yaml).

This is deliberately a bounded profile. It does **not** promise universal live
heart rate or SpO2, RData/raw waveforms, complete sleep summaries/staging, workout
classification, or Readiness/Sleep/Activity/Stress scores. Unknown history bodies
remain opaque wellness data, not clinical measurements. No real key, MAC, serial
or personal history appears in the spec or its vectors.

A dedicated consumer is still required for the authenticated session, strict
multi-frame parsing and atomic cursor persistence, so the spec is
`integration: identify_only` rather than an invitation to send isolated GATT
writes from a generic renderer.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: an existing owner key, or intentional post-reset key installation |
| Primary method | Owner-approved existing local pairing and key export, then BLE bond |
| Alternative | Destructive factory reset followed by installation of a newly generated key |
| Advertised identity | Service `98ed0001-a541-11e4-b6a0-0002a5d5c51b`; local name may be blank after reset |
| Passphrase protection | `not_applicable` (no Wi-Fi); protect the 16-byte key in platform secure storage |
| Confidence | Medium from public implementations; no flow was run by this project |

### Existing owner key (recommended)

1. On a phone that already completed local ring onboarding, use open_oura's
   owner-side Android database export. Account/cloud ring metadata alone is not
   the app-auth key. The detailed upstream phone evidence is not a Gen3/Ring 4
   verification performed by this project.
2. Store exactly 16 bytes in secure storage, never in source, logs or fixtures.
3. Find the custom service and complete the operating system's normal BLE
   bonding/encryption flow. There is no universal numeric PIN.
4. Subscribe to `98ed0003-a541-11e4-b6a0-0002a5d5c51b` and complete the nonce
   exchange below. It repeats on every connection.
5. Read every capability page before selecting a history dialect.

### Intentional reset and key installation (destructive alternative)

Reset erases the existing app-auth key, every BLE bond, on-ring history and the
anthropometric profile. Synchronize first and get explicit owner confirmation.
It is not a connection-repair trick for an already-provisioned ring.

After reset, scan without requiring an `Oura` name, pair every intended host
while the ring accepts new bonds, and reset the stored history cursor to zero.
Generate a fresh random 16-byte key locally and write `24 10 <key>` only to the
intentionally reset ring. Upstream's factory-reset evidence reports `25 01 00`
as the success response. Official-app onboarding can install a different key
and lock the independent client out again.

**Factory reset with the Gen3/Ring 4 charging dock** (upstream-tested, not run
here): remove the ring if seated, seat it for about two seconds, then flip the
powered dock through these confirmations:

1. upside down — wait for blue;
2. upright — wait for red;
3. upside down — wait for magenta/purple;
4. upright — wait for yellow, which starts the reset.

Blinking blue later indicates completion. This is not a Charging Case
button-hold procedure. Yellow starts the erase; do not interrupt it casually.

An already connected, bonded and app-authenticated host can instead send the
advanced `1a 00` protocol reset. Upstream observed the Ring 4 link drop before a
reply, so silence is not itself a success acknowledgement. The vendor app encodes
its factory reset as `1a 01 01` and waits up to 360 s for a `1b` reply; whether the
two forms differ in effect is unknown. Both reset paths
require resetting the next-sync cursor to zero; the hardware path restarted
event time near zero upstream, while the protocol path left it running. Resetting
the cursor must not delete the owner's already-exported archive, which remains
available for deduplication.

**Rebinding:** with the same valid key, a new host needs only its BLE bond and a
fresh nonce authentication. Keep the history cursor across ordinary reconnects.
Only an actual factory reset, or an intentionally independent deduplicated
archive, resets it.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes: encrypted BLE bond plus app-layer authentication |
| Security mode | `app_layer` |
| Bonding | Required; distinct from the app-auth key |
| PIN source | Derived owner key; no universal PIN |
| One central / bond at a time | Unknown; pair intended hosts while a reset ring is open |
| Confidence | Medium; upstream public implementation, not a project hardware run |

Forgetting a phone's OS bond does not rotate the ring's app-auth key or erase its
history. Full removal of ring bonds and key is the destructive reset above.

## Protocol Summary

### GATT

| UUID | Role |
|------|------|
| `98ed0001-a541-11e4-b6a0-0002a5d5c51b` | Custom service |
| `98ed0002-a541-11e4-b6a0-0002a5d5c51b` | Requests |
| `98ed0003-a541-11e4-b6a0-0002a5d5c51b` | Responses/notifications |

Ordinary framing is `tag:u8 | payload_length:u8 | payload`, total length
`payload_length + 2`. Extended operation tag `0x2f` puts the extended operation
first in the payload and includes it in the length. Multi-byte integers are
little-endian unless a field says otherwise. ATT handles and one observed MTU
are not stable protocol constants.

### Application authentication

1. Send `2f 01 2b`.
2. Require `2f 10 2c <15-byte nonce>`.
3. Append `01` as PKCS7 padding and encrypt the one block with AES-128-ECB
   under the 16-byte key. There is no IV and no CBC.
4. Send `2f 11 2d <16-byte ciphertext>`.
5. Only `2f 02 2e 00` is success. A wrong key returns `2f 02 2e 01`; other
   failures can use `2f 02 2f 01`.

The spec carries the public synthetic vector with ciphertext
`a38a8772d3acb6db5c2b516dd56987c8`. `tests/test_oura_ring_spec.py`
independently reproduces it with standard-library AES and also checks the NIST
AES primitive vector.

### Metadata commands

| Operation | Request | Response essentials |
|-----------|---------|---------------------|
| Firmware/API | `08 03 00 00 00` | Tag `09`: four version triplets, then six-byte MAC reversed for display; sanitize it |
| Battery | `0c 00` | Tag `0d`, six-byte payload: percent, charging progress, recommendation, three unknown bytes |
| Serial slot | `18 03 08 00 10` | Tag `19`: zero status then data; scrub serials |
| Hardware slot | `18 03 18 00 10` | Same product-info envelope |
| Product/design code | `18 03 28 00 09` | Same product-info envelope |
| Feature status | `2f 02 20 <feature>` | `2f 06 21 <feature> <mode> <status> <state> <subscription>` |
| Feature latest value | `2f 02 24 <feature>` | `2f <len> 25 <feature> <result> <status> <state> <counter:u16 LE> <data>` |
| Capabilities page | `2f 02 01 <page>` | Extended tag `02`: page count and feature/value pairs; read all pages |

Product-information requests are `18 03 <offset:u16 LE> <length:u8>`. The hardware
ID and serial are ASCII; the product code is binary. Hardware ID prefix `BLB_` is
the Gen3 family (product-code byte 0 is 1 for Heritage, 6 for Horizon), and `ORE_`
or `JAD_` is Ring 4.

Battery and the two feature reads are app-authenticated on keyed rings. Exact authentication gates for
other operations remain firmware-dependent.

### Firmware-update entry (advanced, bounded)

The advanced `0e 01 00` request enters firmware-update mode; it is distinct from
the destructive `1a 00` factory reset and has no factory-reset cursor semantics.
A `0f 01 <result>` response carries its result at raw frame offset 2: `0` accepts
mode entry, `1` reports low battery and `2` reports sleep-analysis busy. Acceptance
does not mean firmware was installed.

The vendor app's "Soft reset" button sends the forced form, `0e 01 ff`, with no
image afterwards. It is neither a factory reset nor a plain reboot; tapping the
dock, which is also called a soft reset, only reboots the ring.

The advanced command and result codes are declared, but this spec still does
not provide a firmware updater. Gen3/Ring 4 images use encrypted
Infineon/Cypress CYACD2 containers with `@EIV` records and are bundled in the
vendor app. There is no container signature field; bootloader-side
plaintext-signature enforcement remains unknown.

The app has two update paths. The bootloader path follows `0e` entry: the app scans
for service `00060000-f8ce-11e4-abf4-0002a5d5c51b` at the ring's normal address. The
in-protocol path uses tag `2b` on the normal service, without `0e`, when capability
0 has a value of 4 or higher; its activate step can refuse a downgrade. Complete
transfer commands, the update-mode name, post-entry timeout, normal exit and
interrupted-update recovery remain open.

Ten stock ring/charger variants are now preserved, including Cooper 1.0.2 and
Nomad2 0.5.0. Ring 4 Oreo is 2.7.0 in the public bundle, while the newer 2.11.0
image remains account-gated. These older images are preservation evidence, not
recommended downgrades or a demonstrated restore path. The Gen3 (3.0.2) and Ring 4
(2.7.0) images are older than the versions upstream reports, and no known command
reads the flash back for a backup.

The pinned upstream source revision passed **200 Rust tests and 13 Python
tests** on synthetic/reference fixtures, with two optional tests ignored for
missing external inputs. Windows encrypted-bond handling and protected key-file
permissions are source-reviewed capabilities; no Windows pairing or physical
ring was exercised here.

### History synchronization

Set the ring clock first. There is one request shape, and reply tag `13`:

```text
12 09 <unix_seconds:u64 LE> <timezone in 30-minute units:int8>
```

Send exact seconds: they date the ring's history. For example, 1700000000 with a
timezone of +2 half hours is `12 09 00 f1 53 65 00 00 00 00 02`. An earlier version
of this page listed a second, counter-style shape; it was the same frame misread,
and using an arbitrary low byte sets the clock up to 255 seconds off.

Optionally send `16 01 02` (reply tag `17`) before history requests. It is a
connection-mode request that lasts for the BLE connection and is reported to
shorten the connection interval. A refusal costs speed only. The six `18 03`
requests this page used to call category registrations are ordinary
product-information reads and subscribe to nothing.

The legacy request is:

```text
10 09 <start_deciseconds:u32 LE> <max_events:u8> <flags:int32 LE = -1>
```

Each legacy event is `tag | length | ring_timestamp:u32 LE | body`; timestamps
are **deciseconds** (100 ms ticks), not Unix seconds. History tags are `>= 0x41`.
Multiple frames can be concatenated in one notification: walk all of them and
reject a truncated trailing frame.

Extended history is selected only when the unit's capability information
establishes support. A ring without it answers `2f 02 00 41`; fall back to the
legacy request. The extended request is:

```text
2f 0c 41 <buffer_id = 0> <start_ms:u64 LE> <max_events:u16 LE>
```

Use `start_ms = canonical_cursor_deciseconds * 100`; 4096 is the recommended
bounded batch size. Extended `0x43` envelopes use uint16-LE lengths and bundle
`control | tag | ext_len | timestamp_varint | body` records. Retain partial length
prefixes, expected sizes and payload across notifications; a summary with an
incomplete envelope aborts the batch.

Timestamp varints use unsigned little-endian base-128 groups with seven data bits
per byte: group `i` contributes `(byte & 0x7f) << (7*i)`. Bit `0x80` means another
group follows and the final byte has it clear. At most ten bytes are allowed; the
tenth must be `0x00` or `0x01` with continuation clear. Reject truncated, overlong
and overflowing encodings.

The first record timestamp is absolute milliseconds. For each subsequent record,
`encoded_ms < 100000000` is a delta added to the previous absolute timestamp;
otherwise it is a new absolute timestamp. Normalize back to deciseconds for storage
and cursor handling without mixing clock domains. The synthetic envelope
`1200aa43026401aa43023202aa430580c2d72f03` covers absolute `100 ms`, delta `+50 ms`
to `150 ms` (normalized to the next decisecond), then absolute `100000000 ms`
encoded as `80 c2 d7 2f`. The similar `80 c2 d5 2f` encoding decodes to
`99967232 ms`, so it is a delta in a subsequent record, not an alternative encoding
of the absolute `100000000 ms` value.

A batch is complete only with its summary:

- legacy tag `0x11`: event count, sleep progress, uint32-LE `bytes_left`;
- extended tag `0x2f` / operation `0x42`: uint16-LE count, progress, uint32-LE
  `bytes_left`, buffer id and result. Any nonzero buffer ID or result fails even
  when `bytes_left` is zero.

Commit raw events and `next_cursor = max_timestamp + 1` atomically only after a
valid summary. Drop replayed events older than the requested cursor and drop/count
jumps over 180 days while committing other valid events. Deduplicate on
serial/tag/timestamp/body. If no accepted event advances the cursor, stop only
when `bytes_left == 0`; otherwise abort with “no progress with bytes remaining,”
without advancing the cursor or repeating the same fetch. Continue while
`bytes_left > 0` only after progress. Do not send the app's
`GetEvent(max_events=0)` acknowledgement; upstream found it behaves as another
fetch and can stall. After `bytes_left == 0`, allow at most three small (<32 event)
live-tail batches, then stop and resume from the cursor next sync.

Normal sync must not start RData. Unknown event bodies are stored raw, without
invented health semantics or scores.

## References

- [open_oura (pinned implementation)](https://github.com/Th0rgal/open_oura/tree/ef5d6c3ac1b22e320a096dcfe4480fc10907ef6f) — protocol, owner-key, sync, reset and DFU-entry request-shape evidence
- Official Android app static review — separate evidence for the forced `0xff` DFU caller and exact accepted/low-battery/sleep-busy result mapping at raw frame offset 2
- [ringverse Oura notes](https://github.com/ringverse/protocol/tree/main/oura) — Ring 4 packet context; not evidence for universal features
- [Oura Ring 4 booklet (archived PDF)](https://web.archive.org/web/20260311041751/https://support.ouraring.com/hc/en-us/article_attachments/38066569084563) — official model safety/regulatory booklet, verified during spec preparation
