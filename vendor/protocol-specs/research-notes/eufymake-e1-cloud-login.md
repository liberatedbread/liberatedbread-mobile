# eufyMake / AnkerMake — cloud account login and device-key provisioning

Clean-room research note. Derived facts only. The mechanism was recovered from
**public** sources, and the one crypto claim that mattered was then checked
against the live API with a throwaway address (no real account, no device).

Sources:

- Two publicly distributed vendor builds, inspected **statically**: the Android
  app **eufyMake** (`com.oceanwing.FDMPrint`, a Flutter app whose Dart AOT image
  and resources carry the endpoint, crypto and model strings), and the macOS
  desktop slicer **Anker Make Studio / "eufyStudio"** (`com.anker.pceufyMake`
  `5.2.1`, whose `libAnkerNet.dylib` carries the matching endpoint set, the
  MQTT AES constant and the P2P-login code path).
- Two public reference clients for the sibling AnkerMake **M5**: the MIT
  **anchormake** project and the **ankermake-m5-protocol** project (`ankerctl`).
  Both carry the login crypto, the fixed server key, and the MQTT key/IV
  verbatim — the shared backend means the M5's published facts apply to the UV
  E1's login and transport.
- The vendor's own published sign-in web bundle (passport / "Make It Real").

The 2026-12-21 follow-up below adds owner-authorized cached-login captures and
pinned public `eufy-ink` / E1 Monitor implementations. It submitted no new
credentials and changed no printer or cloud state. No vendor class or method
names from the closed builds are recorded here; roles are paraphrased.
Third-party SDK symbols (ThroughTek PPPP/CS2) are kept because they identify
the protocol stack. This covers **local discovery, account-login + device-key
provisioning, and transport shape** — not the full print-control command set.

## The shape in one paragraph

The printers are **cloud-account gated**. A client signs in to an Anker/eufy
"passport" account with **email + password** — the password **sealed** before
it leaves the client (ECDH P-256 against a fixed, app-embedded server key, then
AES) — lists the owner's printers, and fetches each printer's keys. Two
different per-device keys come back: the **`secret_key`** (the MQTT
control-channel key) in the device list, and the **`dsk_key`** (the ThroughTek
P2P **login** key) from a separate `get_dsk_keys` call. The client stores both,
plus the printer's `p2p_did`, and from then on reaches the printer locally over
a ThroughTek P2P tunnel (MQTT with AES-CBC payloads), with the cloud out of the
command path. This is the same "one-time cloud login → fetch per-device keys →
store → control locally" pattern as `roborock-local`.

> **Correction to the earlier revision of this note and the E1 spec.** The DSK
> is **not** the MQTT key. The MQTT payload key is the per-device `secret_key`;
> the DSK authenticates the P2P session. They are two different keys fetched by
> two different calls.

## What was confirmed live

One placeholder sign-in was run per host, with a throwaway
`nobody-<hex>@example.com` address and a password sealed exactly as below:

- **The password seal is correct.** `POST /v2/passport/login` answered
  `code: 26006` ("Email address or password incorrect.") — the server **decrypted** the sealed
  password and rejected the account, rather than failing on the ciphertext.
  A crypto mistake would not reach an account-lookup error.
- **Two headers are required** (added 2026-12-28). With `App_name: anker_make`
  and `Model_type: PC` the login answers `26006`, on both hosts. With neither, or
  only one, it answers `code: 10000`, "Failed to request.", and never checks the
  account. `App-Name` / `Model-Type` with hyphens do not count. `Model_type:
  PHONE` works too. `ab`, `App_version`, `Os_type` and `Os_version` made no
  difference. The first version of this note missed the headers.
- **The token-grab calls need only the auth token.** `query_fdm_list` and
  `get_dsk_keys`, called without a token, answered **HTTP 401** — not the
  **HTTP 463** that the separate transport-encryption layer (below) uses to
  demand a key exchange. So that layer is **not** part of the token grab.

Nothing else was exercised: no `code: 0` sign-in, no device, no P2P.

## Hosts (by region)

Account login and the app API share a host, picked by account region:

| Region group | Host |
|---|---|
| US group (US, CA, MX, BR, AR, CU, BS, AU, NZ) | `make-app.ankermake.com` |
| Everything else | `make-app-eu.ankermake.com` |
| China | `make-app.eufymake.com.cn` |

The regional web sign-in surface exposes the same login at
`{host}/passport/login`. MQTT brokers follow the same split:
`ssl://make-mqtt.ankermake.com` (US), `ssl://make-mqtt-eu.ankermake.com` (EU),
`ssl://make-mqtt.eufymake.com.cn` (CN); the desktop build ships a pinned
`ankermake-mqtt.crt`. Non-production `*-qa`/`*-ci`/`*-beta` hosts under
`eufylife.com` / `eufymake.com` are noted only so a reader does not mistake one
for a control endpoint.

## Account login

**`POST /v2/passport/login`** on the regional host, with the headers
`App_name: anker_make` and `Model_type: PC` (JSON body):

| Field | Value |
|---|---|
| `email` | account email |
| `password` | **sealed** (see below), base64 |
| `client_secret_info.public_key` | the client's ephemeral P-256 public key, uncompressed, hex |
| `ab` | region code |
| `verify_code`, `captcha_id`, `answer` | only on a retry (2FA / captcha) |

**The password seal** (confirmed live, and published verbatim by both reference
clients):

1. Generate an ephemeral P-256 keypair.
2. ECDH against a **fixed server public key** baked into every client. The
   32-byte shared-secret **X coordinate** is the AES key; the **IV** is its
   first 16 bytes.
3. AES-CBC/PKCS7-encrypt the UTF-8 password; base64 the result into `password`.
4. Send the ephemeral public key (uncompressed `04||X||Y`, hex) as
   `client_secret_info.public_key`.

The fixed server key is a protocol constant, not a per-user secret — it is
published identically in anchormake, ankerctl and the vendor web bundle, so it
is recorded here (the shining-mask precedent for keys published verbatim across
independent projects):

```
04c5c00c4f8d1197cc7c3167c52bf7acb054d722f0ef08dcd7e0883236e0d72a3868d9750cb47fa4619248f3d83f0f662671dadc6e2d31c2f41db0161651c7c076
```

**Reply** `data` carries `auth_token` (~30 days, `token_expires_at`), `user_id`,
`domain` (the API host for later calls), `nick_name`, `email`, `geo_key`,
`server_secret_info.public_key`, and `fa_info.step` when a second factor is
required.

**Return codes:** `0` ok, unless `fa_info.step` is `26052`; `10000` a required
header is missing; `26006`/`26108`/`26156` wrong email or password; `100032`
captcha required; `100033` captcha wrong; `26052` second factor needed;
`26050`/`26123` emailed code wrong; `26051` emailed code expired; `100023` too
many attempts; `26015`/`26105` inactive; `26084` banned; HTTP `401`
unauthenticated.

**Captcha** (checked live 2026-12-28 with an address that does not exist): the
fifth wrong password in a row answered `100032` with `data.captcha_id` and
`data.item`, a `data:image/png;base64,` URI. Sending a wrong `answer` with that
id answered `100033` with a new id and image. No captcha was solved. A fresh
image comes from `GET /v2/passport/generate/captcha`; an earlier version of this
note gave the path without `/v2`, which is a 404.

**Second factor** (from the vendor's web sign-in, not run with an account): the
reply has code `0`, `fa_info.step` `26052` and a temporary `auth_token`. The
client sends the login again with `verify_code` in the body and the headers
`X-Auth-Token` (that token) and `Country` (the region code). A trusted device
skips it. `/v1/app/sendmsg/verify_code` and `/v1/sms/send/verify_code` both
exist; which one resends the code, and with what body, is not known.

## Device list and keys

**`POST /v1/app/query_fdm_list`**, header `X-Auth-Token`. (The `/v3/app/...` path
answers HTTP 403 with no token or a made-up one, where `/v1` answers 401.) Reply `data[]` carries, per printer: `station_sn`, `station_id`,
`station_name`, `station_model`, `sku_number`, **`secret_key`** (the MQTT key),
`mqtt_status`, `p2p_status`, **`p2p_did`**, `push_did`, `p2p_license`,
`push_license`, `p2p_conn` / `app_conn` (PPPP init strings), `wifi_mac`,
`bt_mac`, `eth_mac`, `ip_addr`, `wifi_ssid`, `product_region`,
`wipn_enc_dec_key`, `wipn_ndt_aes128key`, `main_sw_version`.

**`POST /v1/app/equipment/get_dsk_keys`** 
header `X-Auth-Token`, body `{station_sns: [...], invalid_dsks: {}}`. Reply
`data.dsk_keys[]` is one element per `station_sn`:
`{station_sn, dsk_key, expiration, about_to_be_replaced}`. `invalid_dsks` lets a
client report DSKs it found invalid, to force a reissue.

## The two per-device keys and the control channel

- **MQTT key = `secret_key`.** Hex; decoded to bytes it is the AES key for the
  MQTT payloads, which are **AES-CBC under a FIXED IV**, the ASCII bytes
  `3DPrintAnkerMake`. Confirmed on the M5 by both reference clients (ankerctl
  decodes `secret_key` to the MQTT key and uses exactly that IV) and matched by
  the desktop build's MQTT constant; the decrypt-failure tell is
  `"Mqtt Aes Cbc Decrypt Error!"`. MQTT **username** is `eufy_` + `user_id`;
  MQTT **password** is the account **email**. Broker port reported as `8789`.
  Topics on the M5 are `/phone/maker/<sn>/{notice,command/reply,query/reply}`;
  the UV line inserts a `field` segment
  (`/phone/maker/field/...`, `/device/maker/field/...`). Payloads are JSON
  carrying an integer command type.
- **P2P login key = `dsk_key`.** Per device, with an `expiration`. It
  authenticates the ThroughTek P2P session (the SDK's device-login-with-DSK
  exchange); it is **not** the MQTT key. Its exact length/encoding, and whether
  it is the raw key or a KDF seed, were not recovered.
- Reachability is local over the older ThroughTek **PPPP / CS2** stack
  (`PPPP_*`, `cs2p2p_*`, `ProbeDID`, relay port, `did:`). A LAN-search entry
  point broadcasts a connect-by-id probe (UDP, to `255.255.255.255`) that a
  printer on the same segment answers, bringing the session up in LAN mode
  rather than over relay. The port is UDP **`32108`** and the exchange is
  confirmed against a real E1 (from the owner's own discovery tool):
  - Probe `F1 30 00 00`: magic `F1`, type `30`, big-endian length 0. Sent from
    and to port 32108, to the global and each directed broadcast address.
  - Reply `F1 41 00 14` plus 20 bytes: prefix (8, ASCII, NUL-padded), number
    (uint32 big-endian), suffix (8, ASCII, NUL-padded). Written
    `PREFIX-NNNNNN-SUFFIX`; the prefix seen was `USPRAKM`.
  - The printer's LAN address is the reply's source address.
  - Re-run on 2026-12-28 with an independent script on an E1's segment: the
    reply goes to the probe's source port, so any source port works (32108 and
    ephemeral ports both did). The printer answers the limited broadcast, the
    directed broadcast and a unicast probe, once per probe, from a port of its
    own that is not 32108.
  - The same session's TCP connect scan of the idle printer found one open
    port, 53: a dnsmasq 2.85 resolver that answers recursive queries from the
    LAN. No TLS or WebSocket listener, and no mDNS announcement.

  The ThroughTek SDK credential and the encoded server list baked into the app
  are **not** recorded (a licensed-SDK secret and app internals). File /
  thumbnail / preview transfer has a separate LAN-direct TLS WebSocket path
  (reported from the apps; nothing listens for it on an idle E1).

## The transport-encryption key exchange (separate from the token grab)

`/v3/pc/oauth/key_exchange` and `/openapi/oauth/key/exchange` set up a per-app
ECDH **session that AES-encrypts and HMAC-signs request bodies** on the
`makeitreal` `/v3/pc` and `/openapi` surface — headers like `X-Key-Ident`,
`X-Request-Ts`, `X-Request-Once`, `X-Signature`, `X-Encryption-Info: algo_ecdh`.
Its signals: HTTP `463` re-run the exchange, `461` timestamp skew, `462` retry.
Curve is P-256. **The `make-app` `/v1`,`/v2` surface — the whole token grab —
does not use it** (confirmed live: 401, not 463). It is recorded only so a
reader does not wire it into the login path, where it does not belong.

## Models

The backend is shared across the printer line. The **eufyMake E1** is the UV
printer; the **AnkerMake M5 / M5C** are the FDM 3D printers. The login + key
flow is common to them; model-specific print commands are out of scope here.

## Confidence

- **Confirmed:** the login endpoint and the password seal (live, to the point
  of server-side decryption); that the token-grab calls need only `X-Auth-Token`
  (live 401, not 463); the fixed server key and the MQTT key/IV (published
  verbatim across independent clients).
- **Reported** (recovered by static inspection / shared-backend reference
  clients, not driven on an E1): the device-list and DSK reply field names, the
  P2P stack, the MQTT topics and broker.

## Open questions

- `dsk_key` exact length / encoding, whether it is the raw P2P key or a KDF
  seed, and its `expiration` / `about_to_be_replaced` semantics.
- Whether a cached `secret_key` + `dsk_key` + `p2p_did` set survives the cloud
  being shut down, and what rotation/unbind does to each.
- Whether the port an E1 sends its LAN search reply from is fixed, and where
  the reported LAN-direct WebSocket file path terminates.
- The full command-type vocabulary and MQTT payload formats (out of scope:
  `identify_only`).
## 2026-12-21 — Studio password and API-signing follow-up

A new pass compared four owner-authorized Studio sessions with the shipped
Studio 5.2.1 and current login-page JavaScript. The captures contain cached
account-token logins and 645 signed fetch requests, not fresh password grants.
No browser `shareKey` was recovered, so the captured HMACs were not recomputed.
The constructions below are therefore source-derived, with capture-confirmed
header shapes. Static local keys, account tokens, user IDs, printer/cartridge
serials and shared keys remain outside this note.

### Password field

The two password-login variants are `/v2/passport/login` and
`/passport/login`, followed by `/app/muses/passport/quick_login`. The payload
contains a lowercased email, transformed password, region fields, optional
captcha fields and `client_secret_info.public_key`.

The password transformation is reversible encryption, not a password hash. A
persistent client P-256 public point is serialized as lowercase hex. ECDH with
the supplied or fallback server public key derives an AES-CBC key; its first
16 bytes also serve as IV. Password UTF-8 is encrypted with PKCS7 and
Base64-encoded, without a random IV prefix. The entire login payload then uses
the normal request encryption and HMAC below.

### Key exchange

For a new desktop API key entry:

1. Generate a fresh P-256 pair and lowercase-hex-encode the raw public point.
2. Encrypt the hex ASCII bytes with AES-CBC under an environment-specific
   static local key and random 16-byte IV. The request's `client_public_key`
   is `Base64(IV || ciphertext)`.
3. Generate a fresh `X-Key-Ident` UUID and separate `X-Request-Once` UUID;
   `X-Request-Ts` is Unix seconds.
4. Compute `HMAC-SHA256(ASCII(static_local_key), ts + "+" + nonce + "+" +
   encrypted_client_public_key)` and lowercase-hex-encode the result.
5. Decrypt the returned server public key and derive the P-256 secret. Format
   it as 64 lowercase hex characters and keep the first 32 as `shareKey`.

The inspected desktop key-exchange path does not compare an application-level
response signature before deriving the key. A related Android implementation
does verify one; that is a source-level difference, not a claim about every
native path or a demonstrated bypass.

### Signed API requests

For request bodies:

```text
bodyCipher = Base64(randomIV16 || AES-128-CBC(
    key = hexToBytes(shareKey), iv = randomIV16,
    plaintext = requestBody, padding = PKCS7))
```

`hexToBytes(shareKey)` is 16 raw bytes. The HMAC key is different: it is the
ASCII text of the 32 lowercase hex characters in `shareKey`.

```text
message = ts + "+" + nonce
if body is non-empty and method != GET:
    message += "+" + bodyCipher
X-Signature = lowercaseHex(HMAC-SHA256(ASCII(shareKey), message))
```

GET omits `bodyCipher` even if it sends a body; empty bodies use the short
message. Other headers are `X-Encryption-Info: algo_ecdh` and
`X-Replay-Info: replay`. `X-Auth-Token` and `Gtoken` identify the account, not
the request-HMAC key.

Responses are Base64-decoded and AES-CBC-decrypted with the raw 16-byte key.
The inspected fetch and worker paths do not compare an application-level
response signature before parsing decrypted JSON. TLS is still required; the
finding is not a demonstrated practical account or TLS bypass.

### Capture boundary

All four sessions have the expected 64-hex signature, 32-hex nonce/key
identifier, 48-character auth token and 32-character Gtoken. One key identifier
and auth token were reused across sessions, consistent with cached login state.
A future fresh sign-in/key-exchange capture using a test account should verify
password encoding and both HMAC constructions without exposing production
credentials.

## 2026-12-21 — Public cloud-MQTT implementation cross-check

Two independent implementations corroborate a concrete cloud telemetry path:

- `masto/eufy-ink` at `8c299880bff356b1e817e5fa7bc0f908ab8a025e` (Unlicense);
- `deadmeat75/eufymake-e1` at `2e124c6b5759826bfc0325e298d9834757aa356c`
  (MIT for the monitor code).

The broker is `make-mqtt.ankermake.com:8789` for US/CA/MX and
`make-mqtt-eu.ankermake.com:8789` for EU/GB/DE/FR, with verified TLS and a
matching CA. Broker login is `eufy_<user_id>` with the URL-decoded account
email as password. The device-list `secret_key` is 64 hex characters decoded
to 32 bytes and used directly for AES-256-CBC. The fixed protocol IV is ASCII
`3DPrintAnkerMake`; it is unrelated to the browser ECDH sessions.

Subscribe at QoS 0 to the five concrete per-device/user topics listed in the
spec: wildcard `#`/`+` subscriptions are refused. Then publish the 1027 status
query to `/device/maker/<station_sn>/query` in the 64-byte app-frame form.

Frames use `MA` (`uint16le` final length) or `MB` (`uint32le` final length;
a builder adds 2 when switching to the wider header) and a one-byte XOR
checksum of every preceding byte. Printer broadcasts use
M5=6 and a 24-byte header. App commands require M5=2, a 64-byte header with a
37-byte DeviceGUID and 11 trailing zero bytes. Packet `c0` is complete;
`c1`–`c3` are fragmented. The reviewed monitor accepts only complete frames.
Ciphertext is AES-256-CBC/PKCS7 and may decode to one object or a batched list.

The independent monitor expires ordinary live fields after 120 seconds without
fresh data or on disconnect, and retains expiration dates separately. This is
a cloud-round-tripped telemetry path, not evidence of a passwordless local
connection.
