# Specialized Turbo TCX2 — owner-export encrypted session

> **Status**: Spec Available (untested on hardware; identify-only consumer integration)
> **Protocol**: BLE GATT, TCX2 CRC framing with AES-128-CTR
> **Manufacturer**: Specialized Bicycle Components
> **Manufacturer Status**: Active

## Overview

This is a deliberately narrow **TCX2 owner-export and encrypted-session profile**.
It covers the TCU2 and TCDw2 HMI hardware families listed below. It does not
cover TCU1, TCX1, TCX3, TCX4, unknown hardware, or unverified protocol revisions.

An owner can preserve either the original cloud-wrapped per-bike key or the
derived raw 16-byte key, together with the HMI identifiers and external CLI
address. Once that export exists, unwrapping and BLE session cryptography can
run locally without an account token or cloud connection.

Initial acquisition of the cloud-wrapped value is different: it requires the
owner's account and the key service while that service remains available. The
response arrives already wrapped; which service component creates the wrapper
is unknown. **Offline runtime after export is not account-free first-time
enrollment.** No owner-chosen key-installation path is established, and
replaying a known-good wrapped value is retrieval, **not rekeying**.

The catalogue entry is `identify_only` until a dedicated handler implements
authenticated pairing, strict TCX2/revision identification, owner-secret
storage, fresh-IV acquisition, and encrypted request/response validation. It
declares no telemetry entity and no settings or actuation command. CAN-auth
writes, rekeying, firmware operations, app-cache extraction, and all other
control surfaces are excluded.

## Identity

**Manual selection is mandatory.** The spec uses `discovery.none`: ordinary
catalogue matching can accept a local-name regex alone and cannot express the
required conjunction. There is no executable name, masked-payload,
manufacturer-data, or service-UUID advertisement matcher. Do not select this
profile from a bicycle name, Nordic company ID, or shared GATT service alone.
In particular, `00000001-3731-3032-494d-484f42525554` belongs to the shared TCX
family and does not distinguish TCX2 from TCX1, TCX3, or TCX4.

After the user manually selects this exact profile, a dedicated handler must
satisfy all of these checks:

1. The full local name matches the public Specialized forms: `SPECIALIZED`
   with an optional suffix, `WSBC` plus 3–9 digits and a letter, or the same
   serial form without `WSBC`; the public optional Find My suffix is accepted.
2. Nordic company ID `0x0059` carries an **exactly 10-byte** payload.
3. The decoded HMI hardware is in the TCX2 allowlist below.
4. The connected request service exposes both declared endpoints.
5. The owner record's derived `hmi_id` exactly matches the advertisement's
   `hmi_id`. The address is used only to locate the intended bicycle.

| Payload offset | Length | Meaning |
|---:|---:|---|
| 0 | 4 | HMI serial, unsigned little-endian; render as decimal |
| 4 | 3 | HMI hardware characters joined with periods |
| 7 | 1 | Reserved |
| 8 | 1 | Bike type; not a retail-model or TCX2 selector here |
| 9 | 1 | Advertised system-state hint; no telemetry entity is declared |

| HMI family | Accepted hardware versions |
|---|---|
| TCU2 | `B.4.3`, `B.4.4`, `A.4.4`, `A.4.5`, `A.4.6` |
| TCDw2 | `B.3.2`, `B.3.3`, `A.3.3`, `A.3.4`, `A.3.5`, `A.3.6` |

Name-only, service-only, wrong-length, unknown-HMI, missing-endpoint, and
owner-record mismatch results fail closed. The sole stable identity key is
**`hmi_id = hmi_hardware + ':' + hmi_serial`**. Never fall back to
`hmi_hardware`, `hmi_serial`, or the BLE address alone. The original components
remain necessary for cloud refetch and are owner-identifying metadata. This
compound key prevents hardware-only selection, but global uniqueness and
`hmi_serial` collision resistance are **not established**.

## Owner export and privacy

The external `specialized-turbo fetch-key --json` command emits these fields:

| External CLI field | Cloud-response correspondence | Purpose |
|---|---|---|
| `address` | None asserted; emitted separately by the CLI | Connection locator for the intended bicycle |
| `hmi_hardware` | `hmiHW` | Required component of `hmi_id` and cloud refetch metadata |
| `hmi_serial` | `hmiSN` | Required decimal component of `hmi_id` and cloud refetch metadata |
| `wrapped_key` | `key` | Original 64-character wrapped per-bike value |

Preserve all three identifiers and the original `wrapped_key` unchanged in an
owner-controlled secret store. Derive `hmi_id` from the two HMI fields and use
that compound value alone for stable identity. A programmatic client can instead
retain the derived raw key as 16 bytes or 32 hexadecimal characters; raw key
input is not claimed as a `fetch-key` output field. Use exactly one key form for
a session.

The wrapped value decodes to 48 bytes: a 16-byte wrapping IV followed by 32
bytes whose plaintext is the ASCII hexadecimal form of the raw key. An
owner-supported external client can resolve it offline. **This repository does
not publish the app wrapping constant.** The synthetic tests use a different,
explicitly test-only wrapping key and cannot validate a real cloud response.

Never add these to the durable export:

- a session IV or a wrapping IV mislabelled as a session IV;
- account passwords, access/refresh tokens, or other authorization state;
- app-cache protection values, embedded fallbacks, or extraction output.

Wrapped and raw keys are both secrets. HMI serials and bicycle addresses are
owner-identifying data too. Keep them out of source control, shell history,
logs, issue reports, and shared diagnostics. All identifiers and key material
in the spec and tests are invented.

A replacement retrieval service can replay the same known-good wrapped value
for the same bicycle. Generating a different wrapper only changes what the
client will try; it does not teach the bicycle a new key.

## Pairing, reset, and rebinding

| Property | Value |
|----------|-------|
| Link pairing | Required by the public TCX2+ client documentation |
| Security | Authenticated LE Secure Connections with MITM protection |
| Prompt | OS-managed passkey entry or numeric comparison, depending on the bicycle |
| Bonding | Supported/reusable; no universal single-bond behavior is asserted |
| Application key | Separate wrapped/raw per-bike owner credential |
| One central at a time | Unknown; close other BLE clients if busy |

Pair through the operating system first if the client backend cannot display or
confirm the pairing prompt. No fixed PIN is asserted. OS pairing does not
replace the owner key, and the owner key does not replace authenticated pairing.

**Factory reset:** unknown for this hardware-family profile. The linked 2022
Turbo Vado manual has a model-specific MasterMind reset, but that is not
evidence for every TCU2/TCDw2 bicycle or for key rotation. Do not reset merely
to add a reader, recover a missing key, or attempt rekeying.

**Rebinding:** a replacement client with the same owner export can pair and
request a fresh session IV without cloud access. No factory reset is needed.
Losing the export can make the original account service necessary again;
fresh enrollment of an unbound bicycle is unproven.

## Session framing

Only the request service is in scope:

| Role | UUID |
|---|---|
| Service | `00000001-3731-3032-494d-484f42525554` |
| Response notifications | `00000011-3731-3032-494d-484f42525554` |
| Dedicated-handler requests, write without response | `00000021-3731-3032-494d-484f42525554` |

TCX2 uses notifications rather than ordinary GATT reads for request responses.
The write endpoint has no generic command binding. Realtime, ride-log, and
parameter-write services are deliberately absent.

A packet is always 20 bytes:

```text
byte 0..1   parameter/wire ID, big-endian, CLEAR
byte 2..17  16-byte body with zero padding, AES-128-CTR when encryptable
byte 18..19 CRC-16/CCITT-FALSE, little-endian, CLEAR
```

The CRC uses polynomial `0x1021`, initial value `0xFFFF`, no reflection, and no
final XOR. Compute `binascii.crc_hqx(plaintext_payload, 0xFFFF)` over all 18
plaintext bytes before encryption. The outgoing order is zero-pad, append CRC,
then encrypt only bytes 2–17. Reverse that order on receipt and validate the
CRC over decrypted plaintext. Initialize a fresh AES-CTR context with the same
raw owner key and current session IV for every packet; the IV is the initial
128-bit big-endian counter block, and only one block is transformed.

The following remain clear even after encryption starts:

- a bare `0x0A` negative acknowledgment;
- every frame beginning with `0x0A`, including fresh-IV `0x0A00` and protocol
  revision `0x0A01` control frames;
- an `F8 FF` NAK envelope, whose echoed wire ID is big-endian at bytes 2–3 and
  whose reason is byte 4.

Reject wrong lengths, bad CRC, wrong headers, NAK responses, invalid key/IV
sizes, and malformed controls. Never decrypt a NAK into apparent telemetry or
silently fall back to plaintext after an encrypted-session failure. CRC is not
a MAC, and CTR provides no authentication tag: a well-formed frame alone does
not prove bicycle acceptance or a correct owner key.

### Fresh IV, not durable key material

The session bootstrap request has meaningful payload `0a 00 00`: wire ID
`0x0A00` plus one required zero body byte. Zero-pad it to 18 bytes, append the
CRC, and send it without encryption. Accept only a 20-byte clear `0x0A00`
response with valid CRC and exactly 16 bytes in its body. Those bytes are the
current connection's session IV.

Request a new IV during every identification and hold it only in the active
session context. Do not serialize it with the owner key. “Freshly obtained”
means a new request each time; it does **not** prove IV uniqueness, randomness,
or rotation, so a repeated returned value is not by itself grounds for rejection.

The next protocol-revision exchange also remains clear. A future handler must
finish revision negotiation and strict read-only identity checks before calling
the session established. The synthetic framing vector does not prove that a
bicycle accepts a key.

## Verification and remaining work

The retained independent client at
`4ca99f1a13e603e1d1e46dfe1aeb8bb6fc9eaa10` passed **535 offline tests** here.
That validates its source-level owner-key and session behavior, not live cloud
issuance or hardware compatibility. No bicycle, owner account, real key, real
HMI serial, or real BLE address was used for this spec.

`scripts/test_specialized_turbo_tcx2_spec.py` independently transcribes AES-128,
CTR, CRC framing, the synthetic owner wrapper, advertisement parsing, and strict
rejection cases using only the Python standard library for protocol operations.
It checks exact spec vectors, wrong-key/wrong-IV rejection, NAK/cleartext
handling, durable-export exclusions, and the absence of executable controls.
Compound-verification regressions reject name-only, service-only, missing
endpoints, and owner-record mismatches. A separate regression uses two records
with the same hardware and different serials to prove they produce different
`hmi_id` values and cannot be substituted; it does not claim serial collision
resistance. OpenSSL independently generated the expected synthetic AES bytes
before they were embedded.

Still needed: owner-authorized read-only hardware validation of the exact HMI
allowlist and revision flow; live service/cross-version compatibility; key
lifetime and rotation after reset or component replacement; evidence about IV
uniqueness; and a dedicated encrypted-session handler. Fresh enrollment and
owner-chosen key installation remain unknown and must not be inferred from
wrapped-value replay.

## References

- [2022 Specialized Turbo Vado user manual (English PDF)](https://media.specialized.com/support/collateral/2022_VADO_USER_MANUAL_ENGLISH.pdf)
- [Specialized Mission Control App user guide (PDF)](https://media.specialized.com/MissionControl_User+Guide_final.pdf)
- [Public Specialized Turbo BLE protocol reference at the reviewed revision](https://github.com/JamieMagee/specialized-turbo/blob/4ca99f1a13e603e1d1e46dfe1aeb8bb6fc9eaa10/docs/protocol.md)
- [Independent specialized-turbo client at the reviewed revision](https://github.com/JamieMagee/specialized-turbo/tree/4ca99f1a13e603e1d1e46dfe1aeb8bb6fc9eaa10)
- Machine-readable profile and synthetic vectors: `device-specs/devices/specialized-turbo-tcx2.yaml`
