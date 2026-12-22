# Matic Robot (4MA0001) — bounded local Hermes protocol

> **Status**: Spec Available (untested by this project; identify-only consumer integration)
> **Protocol**: BLE enrollment, then TLS/HTTP2 gRPC over local Wi-Fi
> **Manufacturer**: Matic Robots, Inc.
> **Manufacturer Status**: Active

## Overview

The Matic robot can issue an independent client credential over local BLE and
then accept local-network commands without a cloud relay. The primary evidence
is the [independent Matic client](https://github.com/ProspectOre/matic-home-assistant/tree/00b7054de32a9294f9197ceaba771056dd5927d7)
at `00b7054de32a9294f9197ceaba771056dd5927d7`, including its generated
protobufs and tests. The secondary
[unofficial Matic SDK](https://github.com/Burgess-Software/unofficial-matic-sdk/tree/938a6b67c457c7bbb898c9b3a7e34f9f6493e0bb)
was used only as a cross-check.

This is deliberately a **small** protocol specification. It covers identity,
pairing, recovery, stop, pause, attended resume/dock, three attended binary
settings, and bounded status. It does not flatten the much larger map, plan,
history or frontend protocol into guessed commands. Full-floor and room starts
need mission/partition/region identifiers and session-ownership rules, so they
are omitted rather than replaced with the simpler paused-task `RESUME` payload.
Reset, revocation, reboot and firmware mutation are not generic controls.
Firmware version/update-state reads are reporting, not an update implementation.

`identify_only` is intentional: a consumer needs a bespoke BLE provisioning and
pinned Hermes session handler. The YAML declares no generic `commands` or
`entities`; `protocol_details` is the implementation contract for that handler.

## Hardware and identity

| Property | Value |
|----------|-------|
| Robot model | Matic Robotic Floor Cleaner **4MA0001**, identified by [FCC DA 26-1063](https://docs.fcc.gov/public/attachments/DA-26-1063A1.pdf) |
| Dock model | 4DK0008 (identification only; no dock protocol claimed) |
| LAN service | `_matic_hermes._tcp.local.`, normally TCP 16320 |
| TXT record | `bot_information`: strict standard Base64 of the protobuf below |
| BLE service | `5b14adcd-e995-9e80-c55a-b6c6fb6c612f` |
| Token characteristic | `84b52f26-d3b7-5ebe-ba52-ff38a447788d` |
| BLE name match | Case-insensitive `matic` at a word boundary, or the service UUID |

The advertised `BotInformation` fields are:

| Field | Meaning | Field | Meaning |
|---|---|---|---|
| 1 | serial number (required) | 6 | IPv6 address |
| 2 | display name | 7 | encrypted |
| 3 | hostname (required) | 8 | requires authentication |
| 4 | port (required, nonzero) | 9 | network authentication |
| 5 | IPv4 address | 10 | hardware revision |

mDNS and BLE results are only candidates. The client must validate the robot's
certificate before pairing or sending a credential. A conflict-renamed mDNS host
is accepted only as `canonical-N.local`, where N is 2 or a later integer without
a leading zero; `-1`, `-02`, extra suffixes and other DNS domains do not relax
the identity check. Prefer IPv4 candidates, but validate every selected address.

## Initial setup and pairing

Factory-fresh Wi-Fi onboarding is not reconstructed; use the vendor's
[app/onboarding guide](https://support.maticrobots.com/how-to-download-the-matic-app).
These methods add a local user to an already networked robot.

### Local adapter (primary)

1. In the Matic app, open **Settings > Connectivity > Add another user** and
   enable Pairing mode close to a directly attached, connectable Bluetooth
   adapter. **A Bluetooth proxy cannot pair.**
2. Actively scan for eight seconds. Exclude robots recorded by other entries and
   select one unambiguous candidate. Do not choose a stronger signal or remove
   another entry's bond.
3. Connect first and let the robot initiate its SMP Security Request. Answer it
   through a candidate-scoped `KeyboardOnly` agent; do not race a host-initiated
   pairing request or accept Just Works/numeric-confirmation instead.
4. Enter the six digits shown on that robot, preserving leading zeroes. The code
   lasts approximately 20 seconds, answers one request only, and is never stored
   or logged. Toggle Pairing mode off/on after expiry or rejection. Bound one
   BLE attempt to 240 seconds and the whole setup flow to 300 seconds; retries
   do not extend the outer deadline.
5. Rediscover GATT on the encrypted link (a pre-bond cache can hide the token
   characteristic). Write a `TokenRequest`, then read `BotToken` on the same
   characteristic. Use write-with-response unless write-without-response is the
   only discovered write property. Require the returned nested UUID to match.
6. Open the identity-pinned LAN connection and authenticate with `Handshake`
   and `user_data`. Call `GetBotInfo` and require the expected serial and
   normalized hostname. **Only now save** the credential, leaf pin, serial,
   hostname and issuing BLE address. Never save the displayed passkey.

The protobufs are small enough to implement directly:

```text
TokenRequest { string user_id = 1 }       // fresh canonical UUIDv4
BotToken {
  bytes user = 1;                         // serialized TokenRequest
  bytes hashed_token = 2;                 // robot-issued opaque secret
}
```

Both `BotToken` byte fields must be nonempty. The storage form is standard
padded Base64 of the complete serialized `BotToken`, not Base64 of only the
secret. The gRPC metadata value is:

```text
authorization: Bearer: <base64-serialized-BotToken>
```

### Experimental import (adapterless only)

A host with no local adapter, including a proxy-only host, may import a
credential made on another Bluetooth-capable computer. The helper and its
platforms are not qualified by this spec. It must select the robot deliberately,
use the normal passkey flow, keep the token out of normal output/logs, and use
an owner-only credential file.

Paste only the Base64 `BotToken` into a masked field. A parser may accept outer
whitespace, matching single/double quotes and a case-insensitive `Bearer:`
prefix, but stores canonical Base64. Do not import a helper's BLE address, pin,
serial, hostname, home data or config-entry JSON. A well-formed foreign, revoked
or pre-reset token must still fail **live** pinned authentication. Delete extra
helper-side copies after success. Import learns no new BLE address: first-time
setup stores none, and recovery leaves any existing historical address
unchanged. Diagnostics may report credential presence and `pairing_method`,
never the bearer value.

## TLS and Hermes transport

| Property | Required behavior |
|----------|-------------------|
| Endpoint | TLS over TCP 16320, HTTP/2 with ALPN `h2` |
| CA trust | Verify against the public Matic intermediate CA with partial-chain verification; ordinary DNS hostname checking does not replace the SAN checks |
| CA acquisition | Use the [pinned public CA](https://github.com/ProspectOre/matic-home-assistant/blob/00b7054de32a9294f9197ceaba771056dd5927d7/custom_components/matic_robot/client/matic_intermediate_ca.pem) and verify DER SHA-256 `465e1dc0814caa6cd89bc2eb5710e382c1865064876020a79ba66b69b927a588` before installing trust |
| Leaf pin | Lowercase SHA-256 of the exact presented leaf DER, checked on every connection and transparent reconnect |
| SAN | `DirectoryName` entries with exactly one commonName (`2.5.4.3`), serialNumber (`2.5.4.5`) and role (`2.5.4.72`) |
| Role | `robot_server` |
| Hostname | `rstrip(".")`, case-fold, then remove one trailing `.local`; serial comparison is exact and case-sensitive |
| Timeouts | 10 s certificate/connect/RPC, 30 s collection outer bound, 8 s setting readback |

The public CA is referenced by URL/fingerprint, not copied into the spec. No
real leaf certificate or credential is included.

Hermes gRPC messages have a five-byte prefix: a zero compression byte and a
big-endian uint32 protobuf length. Reject compression, truncation and any length
above 16 MiB before allocating the body. The bounded RPC paths are:

| RPC | Cardinality | Use |
|-----|-------------|-----|
| `/hermes.Hermes/Handshake` | unary-unary | Authenticate with an empty `Unit` request and the bearer metadata |
| `/hermes_bot_info.HermesDiscoveryRPC/GetBotInfo` | unary-unary | Return the `BotInformation` schema above and confirm identity |
| `/hermes.Hermes/FetchCollection` | stream-stream | Read properties/collections; acknowledge sequence IDs on tracked streams |
| `/hermes.Hermes/SendToChannel` | stream-unary | Send one `ChannelRequest` with `end=True` |
| `/hermes_auth.HermesAuth/AuthToken` | unary-unary | Schema completeness; bounded enrollment uses BLE, not an unauthenticated LAN token request |

`ChannelRequest` has `channel_name = 1` and `value = 2`; duplicate the channel
name in `hermes-target` metadata. A response is transport acknowledgement, not
proof of physical effect or task completion. Never automatically replay an
ambiguous command or treat a timeout as refusal.

After `Handshake`, send `user_data` containing the same app UUID as
`BotToken.user`, a nonempty timezone identifier, a signed 64-bit UTC offset and
connection kind IP. The wrapped UUID stores its high and low 64-bit halves as
little-endian fixed64 values. A failed Handshake or user-data write closes the
half-initialized channel.

## Bounded controls

All four robot commands use `channel_name: user_command` and
`hermes-target: user_command`.

| Operation | Inner payload (hex) | Admission and confirmation |
|-----------|---------------------|----------------------------|
| **Stop** | `7a040a022200` | Ordinary, always accessible without map/room/geometry proof. Ends the task; firmware may retain a graceful stop/dock countdown. Do not immediately follow it blindly with DOCK. |
| **Pause** | `4801880101` | Ordinary. Pauses in place; read fresh paused status. |
| **Resume** | `4801880100` | **Advanced, attended.** Require fresh paused status, clear surroundings and no pending STOP settlement. This is not a full-floor start. |
| **Dock** | `12042a020800` | **Advanced, attended.** Apply the full native-activity predicate below, then require a final fresh idle snapshot. DOCK during an active/paused/returning or unresolved-error task can become recharge-and-resume. After STOP, use that predicate; `activity=ready` alone is not permission. |

The three binary settings write `08 00` (disabled) or `08 01` (enabled), then
poll the corresponding property every 250 ms for at most eight seconds. One
fresh pinned-channel **read** retry is allowed; never resend the setting write.
A 16-byte opaque tombstone also decodes disabled; malformed state is unknown.

| Setting | Command channel | State property | Why advanced/attended |
|---------|-----------------|----------------|-----------------------|
| Child lock | `child_lock_enabled_command` | `child_lock_enabled_state` | Changes how a person can operate the robot physically |
| Pet-waste avoidance | `petwaste_enabled_command` | `petwaste_enabled_state` | Changes obstacle-avoidance behavior; attend the next clean |
| Voice | `voice_enabled_command` | `voice_enabled_state` | Activates a separate voice-processing feature; read [Matic's voice-data explanation](https://maticrobots.com/blog/how-your-voice-data-is-handled) first |

## Status

Read `kabuki_state` with `FetchCollection`. The initial request includes an
explicitly present empty `SubscriptionServiceConfig`; its exact synthetic vector
is `0a100a0c6b6162756b695f73746174651a00`. A property response carries bytes in
`value.value_bytes` (field 4), with the deprecated field 3 and nested
`fast_bytes.bytes` fallbacks. A failed state read may be retried once on a new,
freshly pinned channel; malformed state is not a transport retry reason.

The bounded decoder uses:

| Field | Meaning |
|-------|---------|
| 1, packed uint32 | State codes: 104 returning, 106 charge-idle/docked, 107 charging, 119 cleaning, 120/200/302 paused, 206 low charge |
| 2, packed uint32 | Error codes: 205 bag missing, 206 bag full, 207 lid open (observed), 220 mopping water unavailable (reported); retain unknown codes numerically |
| 4 / 5 | Software version / release channel (reporting only) |
| 9, optional float32 LE | Battery fraction: finite only, ×100, round to nearest integer (ties to even), clamp 0–100%; absent/non-finite is unknown |
| 14 / 16 / 17 | Previous area / current area / robot profile; live private text, never copied into public fixtures |

Limit a state payload to 256 KiB, 1,024 top-level fields and 256 codes per list;
text values are at most 512 bytes. Activity precedence is paused (with cleaning,
charging/charge-idle or no errors), returning, charging, docked, cleaning, error,
then ready. Raw codes remain available beside that projection.

### Native inactivity before DOCK

`active_session_key` is read only as presence evidence. A 16-byte tombstone or
an empty field sequence means explicitly absent and yields `b""`; otherwise the
original payload stays opaque, is compared only with `b""`, and is never decoded,
logged, hashed or persisted. Malformed data is unknown. No session identifier is
included in the spec's vectors.

Native activity comes from `kabuki_state`, not from `active_session_key` alone:
returning is unknown, cleaning/paused is active, charging with no errors is
inactive, no errors with no state codes is inactive, and all other combinations
are unknown. With an explicitly empty identity, the no-errors branch can also
classify otherwise-unclassified codes as inactive.

For an ambiguous first snapshot, the docking predicate is exact:

1. Compute native activity from fresh `kabuki_state`. Return a definitive answer
   immediately; returning also stops the sequence.
2. Otherwise read `active_session_key` and require exactly `b""`.
3. Read a second `kabuki_state`. Active now means active; changed state or error
   codes means unknown.
4. Read `active_session_key` again and require `b""` a second time. Only then
   classify the second snapshot with `identity_cleared=true`.
5. After native inactivity is explicitly false, take **another** fresh
   `kabuki_state`. Send DOCK once only if its flags are returning=false,
   cleaning=false, paused=false, charging=false, charge-idle=false and no error
   codes. Docked/charging means already docked and sends nothing; every other
   outcome withholds the command.

Each read keeps the normal RPC/protobuf bounds. The settlement watcher polls
every three seconds for at most 720 seconds, tolerates at most 60 seconds for a
stale initial cleaning/paused edge, and never replays DOCK automatically.

`current_version` exposes software/profile/protocol versions for compatibility
diagnostics. `update_state` maps the first top-level protobuf field number to
idle=1, busy=2, progress=3, error=4, complete=5, available=6; empty or malformed
is unknown. **Neither read establishes an updater, image, signature, trigger or
rollback path.**

## Factory reset, recovery and rebinding

The vendor's [return/reset guide](https://support.maticrobots.com/how-to-return-your-matic)
names **Settings > Troubleshooting Tools > Factory Reset**. Do not issue reset
as a protocol command and do not use it as routine troubleshooting. The exact
robot-side cleared-data list is not established.

The independent client reports that reset presents a new certificate and
rejects pre-reset pairings. Recovery is transactional:

1. At the configured or corrected address, require the Matic CA, `robot_server`
   role, the old entry's exact serial and normalized hostname. Do not compare
   the old fingerprint here; its change is why recovery exists. Refuse a
   different serial before asking for a code.
2. For direct BLE recovery require a **fresh scoped passkey bond**: no reused or
   uncertain bond, and a code requested, submitted and answered for this exact
   candidate. Select only this entry's recorded BLE address, or the sole fresh
   eligible candidate for a legacy entry without one. Never guess or remove
   another entry's bond. Adapterless import follows the same certificate gate
   and must authenticate on the new pin.
3. Fetch identity again, pin the actual gRPC connection to the new fingerprint,
   complete authenticated Handshake/user_data and `GetBotInfo`, and require the
   old serial/hostname again.
4. Only after all checks pass, replace host, port, pin and credential in **one
   write**, then clear the identity Repair. Every failure or cancellation keeps
   the old pin, credential, Repair and plans unchanged.

Trust is Matic CA + serial + normalized hostname. Another Matic-CA key for that
identity could be accepted; the BLE peer is not cryptographically bound to the
TLS identity. `Handshake` authenticates the client to the endpoint, not the
endpoint to the client.

For a router change, no in-place Hermes Wi-Fi credential update is established.
Use the vendor's current onboarding flow rather than factory reset, rediscover,
then revalidate the existing identity and credential before use. Deleting a
client entry removes only local access; it does not revoke the robot-side
credential. No verified per-user revocation command is documented—contact Matic
support when revocation is needed instead of resetting the robot.

## Evidence and verification

The primary revision's public client, generated protobufs and tests are the
source of truth. Its hardware records include v171.10 initial pairing and
v172.12 stop-to-dock behavior; those are upstream evidence, not this project's
hardware tests. The top-level research `RESEARCH.md` does not exist, and no
incomplete OEM app acquisition was used. The secondary SDK corroborates RPC
paths, bearer envelope and fixed commands, but its older `BotInformation` field
map and default-false setting encoding were not substituted for the primary
schema/tests.

`device-specs/devices/matic-robot.yaml` carries exact protobufs, limits,
recovery rules and synthetic vectors. `scripts/test_matic_robot_spec.py`
independently reimplements those rules with the standard library only (YAML and
pytest are just loaders/runners). It covers pairing frames, Base64 discovery,
commands/status, timeout/expiry, a synthetic DER/SAN certificate, and atomic
replacement. It imports no Matic implementation and uses no third-party crypto.
Every certificate, serial, UUID, credential, address and plan in those vectors
is invented.

Still needed: physical confirmation on a 4MA0001, factory-fresh/router-change
behavior, exact reset data loss, a supported per-user revocation route,
external-helper qualification, and the deliberately omitted mission/map/
firmware contracts.

## Owner references

- [Matic 4MA0001 smart-home setup guide](https://support.maticrobots.com/how-to-connect-matic-to-home-assistant) — the vendor's separate official smart-home route, not Hermes evidence
- [Matic 4MA0001 maintenance and care](https://support.maticrobots.com/maintenance-and-care)
- [Matic 4MA0001 Wi-Fi troubleshooting](https://support.maticrobots.com/troubleshoot-wi-fi-connectivity-issues)
- [Independent local pairing and recovery guide](https://github.com/ProspectOre/matic-home-assistant/blob/00b7054de32a9294f9197ceaba771056dd5927d7/docs/hermes-pairing.md)
- [Experimental pairing-import contract](https://github.com/ProspectOre/matic-home-assistant/blob/00b7054de32a9294f9197ceaba771056dd5927d7/docs/pairing-import-contract.md)
- [Independent Hermes endpoint map](https://github.com/ProspectOre/matic-home-assistant/blob/00b7054de32a9294f9197ceaba771056dd5927d7/docs/firmware-endpoint-map.md)
- Machine-readable details and all synthetic vectors: `device-specs/devices/matic-robot.yaml`
