# DJI Power local BLE

> **Status**: Identify-only — source-derived, untested; dedicated authenticated DUML/keyed-configuration handler required
> **Protocol**: BLE GATT, local after owner provisioning
> **Manufacturer**: DJI (active)
> **Models**: Power 2000, Power 1000 V2, Power 1000 Mini; original Power 1000 has a separate boundary

## Overview

The public [`zuyan9/ha-dji-power-ble`](https://github.com/zuyan9/ha-dji-power-ble/tree/01a5be914f31d718cfd27c27b67b1dad34f7f104)
implementation provides local telemetry and control for an already-bound DJI
Power station. Normal traffic is direct between the station and one BLE
central. The only client credential used here is the owner's exported
`pair_key`; no account password, member token, captured credential or serial is
included.

The machine-readable profiles are
[`dji-power-ble.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/dji-power-ble.yaml)
and
[`dji-power-1000-original-ble.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/dji-power-1000-original-ble.yaml).
They are **identify-only**: the dynamic sequence/authentication/reassembly and
preserving keyed-write lifecycle cannot safely become generic one-shot GATT
commands. No unsupported generic `supported` claim is made.

### Model boundary

Advertisements use Bluetooth company ID `0x08AA` (`aa 08` on the wire). The
first manufacturer-payload byte is the model; bit 4 of the second is bound
state. Longer advertisements can contain an owner address, which is discarded
rather than published.

| Model code | Product | Profile here |
|---|---|---|
| `0x94` | Power 2000 | Plaintext DUML; upstream hardware-tested |
| `0x97` | Power 1000 V2 | Plaintext DUML; upstream hardware-tested; display/AC timeouts and rules-push caveat |
| `0x98` | Power 1000 Mini | Plaintext DUML; upstream community hardware test; no expansion polling |
| `0x91` | Original Power 1000 | Separate AES-256-CBC boundary; physical validation pending; no generic controls |
| `0x9E` | Power Auro 2000 Elite | Excluded pending qualification; upstream marks it untested despite a shared app profile |
| Other | Other DJI products, including products sharing `0x08AA` | Reject; never default to Power 2000 |

Bare `0000fff0-0000-1000-8000-00805f9b34fb` is never an identity matcher.
The observed `Power1000Mini-` name prefix is only a fallback clue for scanners
that lose manufacturer data, not proof for activating controls.

## Initial setup, pairing and recovery

| Property | Value |
|----------|-------|
| Existing owner binding | Required |
| Client credential | Owner-exported, exactly 32 ASCII-hex characters |
| Link-layer pairing/bond | None; authentication is application-layer |
| Runtime cloud/account | None |
| Simultaneous centrals | One |
| Factory reset | Unknown; no procedure invented |

Export only the existing `pair_key` through the owner's provisioning route and
store it as a password. This documentation deliberately does not implement an
account-login or member-token route. Close DJI Home and other BLE clients before
connecting. A successful GATT connection or write is not authentication.

If a previously working station rejects its key, the public troubleshooting
guide recommends an **attended physical power cycle**: disconnect inputs, hold
the power button until the screen is dark and outputs are off, then power on.
That is not a factory reset and does not establish a key-rotation procedure.
Do not treat it as a BLE station power-off command; no such command is
documented here.

Changing local readers reuses the current key and re-authenticates. A reset or
rebound station needs its current owner-exported key. Wi-Fi/router provisioning
is outside this BLE document.

## GATT selection

Choose **one complete layout on each connection**, preferring the first when
both exist. Notify and write characteristics must be siblings in the same
service. All requests use write-with-response.

| Preference | Service | Notify | Write |
|---|---|---|---|
| 1 | `0000a002-0000-1000-8000-00805f9b34fb` | `0000c305-0000-1000-8000-00805f9b34fb` | `0000c304-0000-1000-8000-00805f9b34fb` |
| 2 | `0000fff0-0000-1000-8000-00805f9b34fb` | `0000fff4-0000-1000-8000-00805f9b34fb` | `0000fff5-0000-1000-8000-00805f9b34fb` |

Subscribe before sending DUML. If neither complete layout can be subscribed,
clear the GATT cache, reconnect and rediscover once; then fail rather than
mixing handles or reusing a previous connection's layout.

## DUML v1 framing

Multi-byte values are little-endian unless stated otherwise. Requests use
sender `0x02`, receiver `0xAB`, command set `0x5A` and attributes `0x20` on the
plaintext models. Responses set bit 7 (`0x80`); ordinary pushes use `0x00`.
The low attribute nibble is encryption type, zero for this profile.

| Offset | Field |
|---|---|
| 0 | `0x55` start |
| 1 | Complete frame length, low eight bits |
| 2 | Version in bits 7–2 (`1`), length bits 9–8 in bits 1–0 |
| 3 | CRC8 over bytes 0–2 |
| 4–5 | Sender and receiver |
| 6–7 | Sequence, `uint16` LE |
| 8 | Attributes |
| 9 | Command set `0x5A` |
| 10 | Command ID |
| 11 through length−3 | Payload |
| Final 2 | CRC16 over all preceding bytes, stored LE |

Complete length is `13 + payload_length`, in the range 13–1023. CRC8 uses
reflected polynomial `0x8C`, initial value `0x77`; CRC16 uses reflected
polynomial `0x8408`, initial value `0x3692`. Both process each byte by XORing
it into the accumulator and then shifting right eight times, XORing the
polynomial whenever the prior low bit was one. There is no final XOR.

The public client starts sequence at `0x1000`, increments before each request
and wraps at 16 bits. A response completes a request only when sequence,
command set, command ID and the response bit all match. Stale or wrong replies
stay pending until the bounded timeout; valid unsolicited pushes are still
handled. Request and overall connection bounds are 8 and 30 seconds
respectively (client policy, not firmware constants).

### Fragmentation and resynchronization

Notifications can split at any byte and can contain noise, a partial frame or
several frames. Buffer across callbacks. Scan for `0x55` and retain a partial
header. **As soon as four header bytes exist**, require version 1 and validate
CRC8 before waiting for the declared body. A false header such as
`55 ff 07 00` (declares 1023 bytes but has CRC8 `00`, expected `d9`) must not
stall a valid following frame: delete only the false `0x55` and rescan one byte
at a time. With a valid header, check the 10-bit length, wait for the complete
candidate, and verify exact length and both CRCs before exposing a command.
On any later invalid candidate, likewise delete only its first `0x55`; on
success remove exactly that frame. Clear the stream on reconnect.

## Authentication

On every new plaintext session:

1. Send `0x5A/0x6A`, operation `0x00` (`startBind`).
2. Require decoded status `0` and at least four challenge bytes. Use exactly
   those four bytes; a malformed/nonzero challenge gets no key material.
3. Send operation `0x01`, the challenge, the 32 **ASCII characters** of the
   normalized lowercase `pair_key`, and a trailing NUL: 38 payload bytes total.
   Do not decode the key into 16 binary bytes.
4. Require a matched decoded status `0`. A one-byte zero success is valid.

Only a complete status `03` check response of at least five bytes triggers one
retry. Restart the whole handshake on the same connection with a fresh
challenge and fresh sequences; stale replies from the first attempt do not
complete the new requests. A second rejection, other status, short `03`,
malformed response or transport failure ends setup. The retry remains within
the same overall deadline. Never log the key or challenge and do not assume
`03` always means a wrong key.

The original Power 1000 instead uses request/response/push attributes
`0x26/0x86/0x06` and AES-256-CBC with PKCS#7 padding over the entire payload.
Its first encrypted response byte is ciphertext, **not** an authentication
status. Its fixed transport material is separate from `pair_key` and is not
reproduced in this repository. The sibling YAML deliberately stops at that
routing boundary because the public protocol reference says physical
validation is pending.

## Commands and keyed configuration

| ID | Role |
|---|---|
| `0x60` | Keyed configuration GET |
| `0x61` | Battery/interface-power push |
| `0x62` | Keyed configuration snapshot/readback push |
| `0x63` | Keyed configuration SET with per-key status |
| `0x66` | HMS bytes retained privately; no semantics inferred |
| `0x6A` | Local authentication |

GET starts with operation `0x00`, then `(key | 0x1000)` as `uint16` LE for each
key. A single charge-limit request is therefore `00 05 10`. GET replies carry a
`uint32` status before the shared header: `0` and `2` are complete; `1` and `3`
require individual-key fallback. Optional discovery is bounded to 45 seconds
overall and 8 seconds per request.

Snapshots and SETs share a 16-byte header: zero slot `uint16`, marker `0x0010`,
Unix milliseconds `uint64` LE, four zero bytes. Each record is
`key:u8 | 0x10 | length:u16 LE | value`. Require exact bounds, reject duplicate
key IDs as ambiguous, and reject trailing partial records. Preserve omitted
state, but invalidate capabilities when an explicit record is malformed. In
particular, Power 1000 V2 can omit rules key `0x0E` from every GET and supply
it only in `0x62` pushes; that omission does not erase the last valid rules.

For a non-response `0x62` addressed to the app with `attributes & 0x60`
nonzero, acknowledge with payload `01`, reversed addresses, the same sequence,
version and command, and plaintext response attributes `0x80`. This report ACK
is independent of SET confirmation.

Nested lists use `tag:u16 LE | length:u16 LE | value`; every length must fit
its immediate parent and each container must be consumed exactly, with no
trailing bytes. Vehicle-charger SETs use child tag `0x000A` inside outer key
`0x0A`, while readback child tags may differ. Rows can exceed 65 bytes and all
extension tails are preserved. The independent sanitized GET/SET vector uses
read tag `0x100A`, write tag `0x000A`, and an unchanged three-byte tail.

Client declarations have a 12-byte length prefix followed by exactly 12 ASCII
hex characters: `1e00efffff3f` for 1.6.9 and `1f00efffff7f` for 1.7.1. Validate
the prefix, total length and ASCII hex before use. Display/device/AC timeout
options are discrete: device and AC allow `0, 1800, 3600, 10800, 18000, 43200`
seconds; screen allows `0, 10, 30, 60, 300, 1800`. Arbitrary `u32` alternatives
are rejected. Tariff rows require hours `0..23`, minutes `0..59`, and different
start/end times in both read and write paths; overnight and week-boundary
periods remain valid.

### Write lifecycle and safety

**Every control below is advanced, attended and outside generic entity
bindings.** Discovery never writes. Obtain explicit owner confirmation and
keep loads, premises wiring and vehicles attended with a physical recovery
available. Under one operation lock:

1. Read a complete fresh target and all applicable rules/limits. Validate model,
   port/accessory identity, capabilities and reported bounds.
2. Change only the requested field. Preserve other records, rows, child tags,
   mode fields, private meter fields and unknown tails.
3. Send one SET with the required client declaration. Require a four-byte zero
   status for every written key; missing/malformed/nonzero status fails.
4. Read back immediately, then up to eight more times two seconds apart until
   the requested state appears. A GATT or keyed ACK alone is not applied state,
   and readback is not proof of physical power flow. Never auto-resend an
   uncertain SET.

The spec encodes the record layouts and gates for:

- AC, USB-A/C, SDC/SDC Lite and car-outlet switches (`0x0D` + `0x0E`), including
  rule 11 for USB/SDC and rule 21 choosing full-list versus one-row SET.
- Charge limits (`0x05`), with reserve (`0x06`) preserved and re-clamped to
  `discharge + 5` through `recharge` when present.
- Backup reserve, car-charger switch/mode/power/voltage (`0x0A`), Power 1000 V2
  display/device/AC timeouts (`0x0C`), and reported recharge speeds (`0x1E`).
- Energy Saver (`0x18`) and complete tariff schedules (`0x16`), including meter
  privacy, known 86/103-byte tails and rules 5/6/8/17. Grid-tied BLE selection,
  scheduled controls and Auto Resume still require attended model-specific
  physical qualification before a new client offers them.

No cell-level BMS, unrecognized SDC consumer/HMS semantics, firmware update,
bootloader or recovery operation is supplied. Raw expansion/accessory/parallel
records, meter identifiers/brands and unknown records are not safe public
fixtures.

## Read-only telemetry

`0x61` uses the shared header and nested `tag:u16 | length:u16 | value` trees.
Every nested length must fit its parent and every parent must be consumed
exactly; truncated children, partial headers and trailing bytes are rejected.
Tag `0x3020` carries aggregate and primary percentage (hundredths), duration in
minutes, time type, optional signed temperature (hundredths °C with validity
status), and primary charge direction. Tag `0x3030` carries total input/output
watts and nested `0x3031 → 0x3032 → 0x3033 → 0x3034` interface groups and ports.

Charging requires both time type and total input: type 1 with input above zero
is charging; type 1 at zero is not charging; type 0/2 is not charging. Input
power alone is insufficient. Recharging time may remain present at zero watts.
Group 1 input is charging input; group 1 output is grid feed only when fresh
Energy Saver/rules establish that capability. Group 2 output is AC, group 3 is
USB/DC. Idle ports may disappear and aggregate to zero.

Recognized `0x3038 → 0x3039 → 0x303A` accessory rows provide solar/car/grid
power and voltage after discarding their 16-byte serial head. Consumer rows
`0x3035 → 0x3036`, unknown SDC values and HMS remain uninterpreted private
diagnostics.

## Evidence and validation

Evidence is the pinned public implementation and its deterministic tests, now
corroborated by the retained `RESEARCH.md` and `protocol-verification.log`.
Those report the same source revision, exact offline frame/CRC checks and 102
`test_duml` checks. The public focused DUML/GATT suite passed **108/108** (102
DUML plus six GATT-layout tests). DJI Home 1.7.5 strings confirm continuing
code surfaces, not unchanged byte-level serializers or model behavior. No
incomplete string reconstruction is used as protocol evidence.

The independent standard-library tests in `scripts/test_dji_power_spec.py` are
offline checks, not hardware verification. They use invented pair keys,
challenges, timestamps, accessory metadata and measurements to check exact
CRC/frame vectors, every split point and arbitrary chunking, early-header
noise/corruption recovery, authentication success/retry/failure, keyed
preservation/readback and sanitized reports.

The upstream marks Power 2000, Power 1000 V2 and Power 1000 Mini as
hardware-tested; this project did not repeat those tests. Auro is explicitly
untested there, and the original model's encrypted implementation has a
specific physical-validation-pending caveat.

## References

- [Pinned public implementation and tests](https://github.com/zuyan9/ha-dji-power-ble/tree/01a5be914f31d718cfd27c27b67b1dad34f7f104)
- [DJI Power 2000 User Manual v1.2](https://dl.djicdn.com/downloads/DJI_Power_2000/UM/20250731/DJI_Power_2000_User_Manual_v1.2_en.pdf) — correct vendor PDF verified 2026-11-29
- [DJI Power 1000 V2 User Manual v1.0](https://dl.djicdn.com/downloads/DJI_Power_1000_V2/20250709/DJI_Power_1000_V2_User_Manual_v1.0_en.pdf) — correct vendor PDF verified 2026-11-29
- [DJI Power 1000 Mini User Manual v1.00](https://dl.djicdn.com/downloads/DJI_Power_1000_Mini/UM/20260420/DJI_Power_1000_Mini_User_Manual_v1.00_en.pdf) — correct vendor PDF verified 2026-11-29
- [Original DJI Power 1000/500 User Manual v1.0](https://dl.djicdn.com/downloads/DJI_Power_1000_Power_500/UM/20240411/DJI_Power_1000_500_User%20Manual_v1.0_EN.pdf) — correct vendor PDF verified 2026-11-29; shared manual does not establish Power 500 BLE compatibility
