# Schlage Smart Locks (Sense / Encode family)

> **Status**: Complete
> **Protocol**: BLE (uWeave GATT); WiFi is cloud-relay only
> **Manufacturer**: Schlage (Allegion)
> **Manufacturer Status**: Active

## Overview

Schlage's Sense (BE479), Encode (BE489), Encode Plus (BE499), Encode Lever
(FE789) and Arrive (BE459) smart locks share a proprietary BLE protocol: a
uWeave-derived GATT profile carrying CBOR "Privet" RPC inside an AES-128-EAX
session channel, paired via SPAKE2/P-224 against the lock's printed programming
code. The protocol carries lock/unlock, state (battery/door/alarm), settings,
access codes, history logs, time sync, firmware OTA and factory reset **over
BLE with no cloud**, but not every model has been shown to accept all of it.

What third parties report testing: local pairing on a Sense BE479 and an Arrive
BE459; state reads and a physical lock and unlock on an Encode BE489WB and an
Encode Plus BE499WB2, using tokens from the owner's account. Local pairing on
the Encode family is unproven, and nobody has reported testing the Lever. The
Sense Pro (BE889) is not covered here.

The WiFi radios on the Encode family have **no local-network API at all** —
runtime WiFi traffic is a cloud relay (REST + MQTT-over-WebSocket against
`*.allegion.yonomi.cloud`). This page documents the BLE path, which is the
local-control surface. Schlage/Allegion is an active manufacturer; this spec
exists because local control matters for latency, privacy and resilience, not
because the vendor disappeared.

Protocol facts here were recovered from the Schlage Home Android app
(`com.allegion.leopard` 3.6.0 and 6.1.0, jadx) and cross-checked against the
independent Go reimplementation
[schlage-uweave](https://github.com/huguesb/schlage-uweave) and the BLE client
and protocol notes in [pyschlage](https://github.com/dknowles2/pyschlage). All wire facts are *(reported)*: static analysis and
third-party implementations are not hardware confirmation, and this project
has not replayed them against a lock.

## Hardware

| Property | Value |
|----------|-------|
| Models | Sense BE479, Encode BE489, Encode Plus BE499, Encode Lever FE789, Arrive BE459 |
| Radio | BLE (all); WiFi (Encode family, Arrive); Thread + NFC (Encode Plus) |
| FCC ID | XPB-JACKALOPE (Encode Plus; EFR32MG12 BLE/Thread + NXP NFC) |
| App | Schlage Home, `com.allegion.leopard` |

### Per-model radios and local paths

| Model | Radios | Local control path | Cloud-only bits |
|---|---|---|---|
| Connect BE468/BE469 | Z-Wave S2 | Z-Wave (different product, not this page) | — |
| Sense BE479 | BLE (+ optional BR400 WiFi adapter) | **uWeave BLE** or Apple HAP-over-BLE (mutually exclusive) | CAT minting for non-owner users |
| Encode BE489 | WiFi + BLE | **uWeave BLE** | WiFi onboarding (JITR), CAT minting, firmware metadata |
| Encode Plus BE499 | WiFi + BLE + Thread + NFC | **uWeave BLE**, or HomeKit over Thread/BLE + NFC Home Key | same as Encode |
| Encode Lever FE789 | WiFi + BLE | **uWeave BLE** (untested) | same as Encode |
| Arrive BE459 | WiFi + BLE | **uWeave BLE** | same as Encode |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes — SPAKE2 pairing, or your own account's tokens, before any command works |
| Method | `ble_provisioning` |
| Find it by | Manufacturer data under company ID 315 (`0x013B`, Allegion); do not filter on a service UUID |
| Pairing secret | Programming code printed inside the lock |
| Confidence | medium (decompiled app + working open implementation; not replayed on hardware by us) |

**Pairing secret**: the programming code on the label inside the lock (and in
the manual). Possession of it plus BLE range equals full local control — treat
it as a physical secret. Pairing must happen in Schlage mode; a lock paired to
HomeKit must be switched modes first, which wipes access codes. On an Arrive,
press the button on the inside briefly and let go: holding it can reset the
lock.

**An Encode that is already set up** does not need pairing. Its owner can read
the lock's SAT and CAT (hex strings) once from their own Schlage account, store
them like a house key, and use them over BLE in auth mode 2. A third party
reports this on a BE489WB and a BE499WB2. How long the tokens last is not known.
If the lock's connection confirm carries a nonzero flag byte, it wants a fresh
token from the vendor cloud; only 0 has been seen.

**Factory reset**: available over the protocol itself (trait 3 op 3, flagged
`advanced`) — clears access codes, paired credentials and configuration. The
physical button sequence is per-model in Schlage's manuals and is not
reproduced here.

**Re-pairing / rejoining**: a paired client reconnects with its stored SAT/CAT
macaroons, reruns the session handshake (phase C) and authorizes with the CAT —
no reset, no programming code. One active BLE session at a time: while a third-party client
is connected, the official app silently falls back to its cloud path.

## Protocol Summary

### BLE Services

| UUID | Name | Notes |
|------|------|-------|
| `883f45ec-14cb-46aa-9864-9a4e782b33d0` | uWeave Profile | the local control path; **not** advertised — discovered after connect |
| `26002998-e001-4812-8c08-5cd2afda0830` | RxData (lock→client) | indicate (CCCD `00002902-…`) |
| `ff530c78-cd50-4bb9-bbd4-0712f32b3796` | TxData (client→lock) | write |
| `7f0dee73-4a3f-4103-98e6-a46cd301bdfb` | FW Update "General" | FWImageVersion `BCDE3B9E-…`, LeopardControlPoint `44FF6853-…` (`{1,1,1}` check the received image / `{2,1,1}` commit the flash) |
| `1f6b43aa-94de-4ba9-981c-da38823117bd` | FW Update "DataTransfer" | RxLength `048D8799-…`, RxData `66B7C7FD-…`, RxCRC `507EFC3F-…`, RxACKNAK `1DC15719-…`; a transfer opens with a 20-byte RxLength write, `00 00 02 08` + 16 zero bytes |

The UUIDs ship as JSON raw resources in the APK (`res/raw/sense_gatt_profile.json`,
`res/raw/firmware_gatt_profile.json`), byte-identical between app 3.6.0 and
6.1.0.

### Advertisement

Payload under company ID 315, with the two company-ID bytes removed: `[0]`
layout version (1 = the flat layout given here), `[1:3]` platform, `[3]` 1
factory reset / 2 commissioned / 3 not connected, `[4]` security version,
`[7:13]` MAC. Platforms: `0008` Sense, `0009` Encode, `0017` Encode Plus, `0018`
Encode Lever, `0029` Arrive, `0030` Sense Pro. Check platform and MAC before
connecting: any lock answers the connection request, and one your tokens do not
belong to then goes silent, which looks like a protocol fault.

### Fragmentation

The packet size is 20 bytes, carried in the connection request and independent
of the ATT MTU: every write/indication is
`1 header byte || ≤19 payload bytes`. Header = `(packetCounter mod 8) << 4 |
flag`; flags `0x8` FIRST, `0x0` CONTINUATION, `0x4` LAST, `0xC` SINGLE. Control
packets set bit 7 with the command in the low nibble (0 = connection request,
1 = connection confirm). Maximum reassembled message block: 1024 bytes.

### Pairing phases A–D

The app is always the client; the lock is the server. Long-term credentials are
two macaroons: **CAT** (Client Authorization Token) and **SAT** (Server
Authentication Token). A full pairing runs A→D once; every later session enters
at C with fresh randoms and then authorizes with its stored CAT.

- **Phase A — unsecured connection request.** Connect, discover services,
  enable RxData indications, send the control packet (cmd 0) with crypto mode
  0: `80 0001 0001 0014 00` (header, minimum and maximum version, packet size,
  crypto mode). One write, unencrypted.
- **Phase B — SPAKE2/P-224 pairing** (password = printed programming code):
  1. Client sends pairing start `{1:2, 2:1, 16:{0:1, 1:0}}`.
  2. Lock replies `{17:{0:sessionID, 1:serverCommitment(56B)}}`.
  3. `passwordHash = BigInteger(SHA256(code)[0:28])`; client commitment
     `T = x·G + passwordHash·KM` (56-byte affine x‖y, no prefix); shared key
     `K = x·(S − passwordHash·KN)`; pairing-phase AES key = `K[0:16]`.
  4. Timestamp proof = AES-128-EAX (96-bit tag) of `CBOR({0:unixTimeSec})`
     under that key with fixed 1-byte nonces (`0x00` client→lock, `0x01`
     lock→client).
  5. Client sends `{1:3, 2:2, 16:{0:sessionID, 1:clientCommitment,
     2:encryptedTimestamp}}`. The session ID can be negative; echo it unchanged.
  6. Lock replies `{17:{0:EAX blob}}` → decrypt → `CBOR {0:CAT, 1:SAT}`. Save
     both before going on, then disconnect and reconnect for phase C. Error 51
     means a wrong programming code; 145 means already paired, reset needed.
- **Phase C — secure connection request + SAT extension** (the session
  resumption entry point): one 20-byte write, `80 0001 0002 0014 02` (crypto
  mode 2, `TOKEN_SHA256`) followed by a raw 12-byte `clientRandom`. In the
  reply, after the header byte, `serverRandom` is bytes `[4:16]` for version 1
  and `[5:17]` for version 2, where byte 4 is a flag. The client appends the
  one-byte caveat `0x14` to the SAT and replaces its tag with `HMAC-SHA256(satTag,
  bstr(0x14 ‖ bstr(1 ‖ clientRandom ‖ serverRandom)))` truncated to 16 bytes
  (`bstr` = CBOR byte string), and sends it. The lock answers with exactly the
  16-byte tag for value 2. Session keys, from the original SAT tag:
  `IKM = 0x02 ‖ clientRandom(12) ‖ serverRandom(12) ‖ satTag(16)`, then
  HKDF-SHA256 with the fixed 32-byte salt
  `008A393622041F5F0FC75D97DAEE6E81CBBB2BC74F9CCC91E75E77A56B4A4B05`,
  `expand(info="session key", 32)` → first 16 bytes AES-128 session key, last
  16 nonce base.
- **Phase D — authorization and access-control claim:**
  `{1:5, 2:3, 16:{0:1, 1:0, 2:CAT}}` → `{1:24, 2:4}` (claim) → lock returns the
  new CAT → `{1:25, 2:5, 16:{0:CAT}}`. The auth mode follows the token: a CAT
  issued by pairing uses mode 1 (`16:{0:1, …}`) on every session, and one issued
  by claim or by the cloud uses mode 2 (`{1:5, 2:1, 16:{0:2, 1:0, 2:CAT}}`). Then housekeeping: timezone, DST, read
  serial/model/firmware. Store `{sat, cat, authMode, userId, model, serial,
  mac, firmware}`.

### Session cipher

AES-128-EAX, 96-bit tag, no AAD. Nonce =
`nonceBase(16) ‖ senderID(1) ‖ counter(3, big-endian)`; client→lock senderID
`0x01`, lock→phone `0x03`; counters from 1 per session. Whole CBOR messages are
encrypted before fragmentation; reassemble, then decrypt.

Reconnect before record 256 in either direction: known clients build the counter
differently past 255. Send one request at a time, each with a deadline. There is
no heartbeat. After a timeout or lost link, start again with a full handshake and
read the state before doing anything else.

### Macaroon wire format

One CBOR byte string holding two consecutive CBOR items: `array(N)` of caveat
byte strings, then `bstr(mac_tag)`, which is not an element of the array. The tag is
an HMAC-SHA256 chained over caveats, truncated to 16 bytes. Attenuation appends
a caveat and recomputes the tag. CAT/SAT are **bearer tokens** — a dumped
client database plus BLE range grants control without the programming code.

### Command layer (CBOR "Privet" RPC)

Envelope: request `{1:apiId, 2:requestId, 16:{0:trait, 1:attribute, 2:data}}`;
success result at key `17` (often nested 17→17); error code at `3 → 4`, or at
`17 → 18` for a command that ran and failed.
apiIds: 2=pairing start, 3=pairing confirm, 5=auth(CAT), 6=state query,
8=trait/property RPC, 24=claim, 25=claim confirm. Key 2 is a request id: required,
echoed in the reply, and not a selector, so a "read" id does not make a request a
read. Traits: 1=LockData, 3=History/DeviceMgmt, 4=AccessCodes,
5=LockConfig, 6=WiFi.

!!! danger "Never scan attribute ids on traits 3 and 4"
    There the attribute *is* the operation. Trait 3 attribute 3 is the factory
    reset. Trait 4: 0 add, 1 delete one, 2 delete all, 4 overwrite, 5 read, 6 set
    cursor. A third party's probing deleted every code on a lock.

| Operation | Wire format | Verified |
|---|---|---|
| Lock / Unlock | `{1:8,2:7,16:{0:1,1:0,2:{0:stateOrdinal,1:userId(16B BE)}}}`; userId only attributes the log entry | in app code |
| Lock state | `{1:6,2:3}` → keys 0=status, 12=batteryState, 14=alarm selection, 17=operating mode, 20=main FW, 21=battery %, 25=doorState; a missing key means unknown | reported |
| Read info | `{1:8,2:4,16:{0:1,1:P}}` P: 2=mfr, 3=model, 4=serial, 5=main FW, 7=time, 8=keypad FW, 10=mfr, 11=label, 12=battery %, 15=ext FW | in app code |
| Set time | saveData trait 1 prop 6 (unix secs) | reported |
| Read settings | trait 5: 3=beeper, 5=autoLockTime, 9=alarmMode, 11=alarmSensitivity, 13=lockAndLeave, 15=codeLength, 19=DST, 21=tz, 27=opMode (26/27 answer error 5 on BE459) | reported |
| Write settings | trait 5: 2=beeper, 4=autoLockTime, 8=alarmMode, 10=alarmSensitivity, 12=lockAndLeave | reported |
| Set timezone / DST | trait 5 prop 20 (signed quarter-hours of standard-time offset, -20 = UTC-5) / `{1:8,2:1,16:{0:5,1:18,2:{0:1,1:start,2:end}}}` | reported |
| Set access-code length | `{1:8,2:2,16:{0:5,1:14,2:{0:len}}}` | in app code |
| Add/update access code | `{1:8,2:3,16:{0:4,1:(0=add,4=update),2:{0:codeUuid(16B BE),1:name,2:code,3:sched1,4:sched2,5:blocked,6:start,7:end}}}`; the code is an integer (leading zeros are lost), and 6/7 are lock-local time encoded as UTC | in app code |
| Delete code / delete all | `{1:8,2:2,16:{0:4,1:1,2:{2:code}}}` / `{1:8,2:5,16:{0:4,1:2}}` (advanced) | in app code |
| List codes | check `{1:8,2:3,16:{0:4,1:6,2:{0:0}}}` + read `{1:8,2:4,16:{0:4,1:5}}` (one record per read; the check is not a count, follow key 0x0A) | reported |
| History logs | check `{1:8,2:2,16:{0:3,1:0,2:{0:0}}}` + read `{1:8,2:3,16:{0:3,1:1}}`. **Keep that last 1 fixed**: 3 there is the factory-reset attribute | reported |
| Factory reset | `{1:8,2:2,16:{0:3,1:3}}` (advanced) | reported |
| WiFi credentials | `{1:8,2:4,16:{0:6,1:0,2:{0:ssid,1:password,2:security}}}` | reported |
| WiFi JITR payload0 | `{1:8,2:4,16:{0:6,1:2,2:{0:payload0Bytes}}}`; status `{1:8,2:5,16:{0:6,1:4}}` → 0 stopped, 1 started, 2 success, 3 AP error, 4 host error, 5 IP acquired, 6 AP error from wrong credentials (newer app) | reported |
| Firmware OTA | separate GATT profile (above) | UUIDs in app resources |

Enums (lock-state names as schlage-uweave's `PROTOCOL.md` gives them): lock
state 0=UNLOCKED, 1=LOCKED, 2=JAMMED, 3=UNKNOWN, 4=MOTOR_JAMMED,
5=PASSAGE_MODE, 6=DEADLOCKED. doorState 0=unknown, 1=open, 2=closed, 3=faulty.
batteryState 0=normal, 1=low, 2=critical. Alarm 0=off, 1=activity, 2=tamper,
3=forced entry; alarm sensitivity 1=most sensitive to 5=least. Operating mode has
two scales: property 27 reads 0=Schlage BLE only, 1=simultaneous BLE+Matter
(supported hardware only), while lock-state key 17 uses 1=Schlage, 2=HomeKit,
3=simultaneous.

**Access codes over BLE depend on the model.** The vendor app manages them this
way on the Sense only, and sends WiFi models nothing but delete-all. Third
parties report add, list and delete on a BE459 and reading on a BE499WB2; other
models are unknown.

## What needs the cloud — and what doesn't

The protocol needs **no cloud**, once you hold tokens, for lock/unlock, state
(battery/door/alarm), settings, access codes (depending on model), history
download, time sync, firmware OTA mechanics and factory reset.

Genuinely cloud-dependent:

- **First-time WiFi onboarding (Encode family):** the lock's AWS IoT identity
  ("payload0" JITR blob) is minted by `factory.allegion.yonomi.cloud` and
  pushed to the lock over BLE (trait 6 prop 2). No cloud, no WiFi onboarding.
- **CAT minting for non-owner users on non-Sense locks** (CatStar service).
- **Firmware metadata and binaries** (`api.allegionengage.com` — metadata at
  `GET /api/firmware/{platformType}`, binary URL server-supplied, and the app
  verifies content-length only; WiFi locks can also self-download over WiFi,
  manual trigger: interior button ×5).
- **Remote access, push notifications, multi-user invites.**

The consumer cloud path itself is AWS Cognito SRP login plus REST
`api.allegion.yonomi.cloud/v1` with an API-key header, realtime via per-device
MQTT-over-WebSocket, TLS-pinned to Amazon Root CAs. (The app-embedded key and
secret are vendor client credentials; only the shape is recorded here, per the
clean-room rules.) There is **no local WiFi runtime API**: the app never opens
a socket to a lock and the lock hosts no softAP or listener (3.6.0 code-level
confirmation, 2026-08), no SSDP, and the only mDNS observed is the Encode
Plus's HomeKit `_hap._udp` record — Apple's protocol, mutually exclusive with
Schlage-mode pairing. A full-/16 LAN census of a household with three
commissioned locks (2026-08-14) found no lock-like listener on any host. The
one local WiFi surface in the family is the Sense's optional **BR400 adapter**,
which exposes an *unauthenticated* LAN HTTP API — including a firmware-update
endpoint taking an arbitrary URL — documented in
`research-notes/schlage-wifi-local-surface.md`; it is accessory-scoped and
does not exist on Encode-family locks.

## Live verification (2026-08)

Read-only check against three commissioned household locks (front / kitchen /
laundry doors), 2026-08-14, BlueZ + bleak on the home LAN. No pairing was
attempted (SPAKE2 needs the printed programming code) and nothing was written
to any lock.

- **BLE presence confirmed**: one lock was captured advertising once — complete
  local name `SCHLAGE` + 8 uppercase hex digits (serial-looking suffix),
  address beginning `B7:AC:C2` (partially recorded), RSSI −74 dBm, manufacturer
  data under Bluetooth company ID **315 = Allegion** embedding a MAC. Which
  door it belongs to is not yet mapped.
- **Don't key on the link address**: both observed lock addresses had the
  locally-administered bit set, but the address type was not recorded, so whether
  they rotate is unknown. (This page used to call them random-static; that bit
  does not show it.) The spec's `discovery.identity` keys on the MAC inside the
  Allegion manufacturer data, which stayed stable across third-party scans, and
  falls back to the full `SCHLAGE<hex>` local name, which can be missing. Scan
  filters should match the Allegion company ID **315**, *not* the DataTransfer
  service UUID, which the observed lock did not advertise at all.
- **Advertised-UUID claim not observed**: that single advertisement carried
  **no service UUIDs** — not the DataTransfer UUID
  `1F6B43AA-…` this page then listed as advertised. Third parties report the same
  for a BE489WB and a BE499WB2, so it is now only a hint for older Sense locks.
- **Idle locks barely advertise**: ~75 minutes of further scanning caught zero
  more advertisements from any of the three locks, so no GATT connection —
  and hence no GATT-table verification — was possible. The service tables
  above remain app/Go-library-derived. To verify on hardware, wake a lock
  (keypad touch) while scanning.
- **No HomeKit-mode unit**: no lock advertised `SENSE  ` (HAP-over-BLE) and no
  `_hap._udp` mDNS record exists on the LAN — no Encode Plus in HomeKit mode
  here.
- **LAN silence consistent with "no local WiFi API"**: full mDNS enumeration
  and an SSDP M-SEARCH turned up nothing Schlage; no Schlage/Allegion OUI
  exists in the IEEE registry, so lock IPs couldn't be identified for port
  scanning. The locks make no LAN discovery announcements at all, matching the
  cloud-relay-only claim (absence-of-evidence caveat applies).

## Building a local client

- **Fastest:** [schlage-uweave](https://github.com/huguesb/schlage-uweave)
  (Go) already implements transport, pairing, macaroons, session crypto and
  the command map.
- **DIY (e.g. Python + bleak):** implement fragmentation, phases A/C, AES-EAX
  with the nonce construction above, HKDF with the recovered salt, and the
  CBOR tables. All constants are on this page and in
  [`device-specs/devices/schlage-smart-locks.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/schlage-smart-locks.yaml).
- One active BLE session at a time; while your client is connected, the
  official app falls back to cloud.

## Tools Used

- [x] apkeep (APKPure) — APK acquisition: `com.allegion.leopard` 3.6.0
  (sha256 `73ad7395…`) and 6.1.0 (sha256 `0e87604d…`)
- [x] jadx 1.5.1 — decompilation (3.6.0 readable; 6.1.0 Java is packed by a
  commercial protector, resources extracted directly)
- [x] Cross-check against the public Go implementation

## References

- [schlage-uweave (Go)](https://github.com/huguesb/schlage-uweave) — independent reimplementation of the BLE protocol, used as the cross-validation oracle
- [pyschlage](https://github.com/dknowles2/pyschlage) — Python client for the Schlage cloud API, which backs the Home Assistant `schlage` integration, plus an experimental BLE client
- [FCC ID XPB-JACKALOPE](https://fccid.io/XPB-JACKALOPE) — Encode Plus internals
- Apple Platform Security — HomeKit/HAP cryptographic design (not re-derived here)

## Contributors

- Liberated Bread research — APK teardown and verification against the Go implementation
