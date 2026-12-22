# eufyMake E1 / AnkerMake M5 / M5C

> **Status**: Identify-only (capture-verified; no independent client driven)
> **Protocol**: Cloud HTTPS/MQTT + local MQTT over a ThroughTek P2P tunnel
> **Manufacturer**: Anker (eufyMake / AnkerMake)
> **Manufacturer Status**: Active

## Overview

The eufyMake **E1** (V8260 UV printer) and AnkerMake **M5 / M5C** are locally
controllable but cloud-authenticated. A client needs the printer's **MQTT key**
(`secret_key`), **P2P login key** (`dsk_key`) and **P2P identifier**
(`p2p_did`), all provisioned through the vendor account before local control
can begin. Four owner-authorized Studio sessions on 2026-12-20 established the
E1's local command vocabulary; current Studio/login-page source and two public
implementations fill in cloud signing and telemetry.

| Surface | Purpose |
|---|---|
| Cloud HTTPS API | Account login, ECDH key exchange, printer enumeration, DSK provisioning, projects and wear-part data |
| Cloud MQTT | Verified-TLS telemetry and off-LAN commands on port 8789 |
| Local ThroughTek P2P | LAN-shortcut command, status and file channels when the client has the P2P ID/key |
| LAN-direct TLS WebSocket | File, thumbnail and preview transfer |

- **Enumeration / identity**: cloud. `POST /v1/app/query_fdm_list` after login is
  the only established way to learn a printer's identity, its MQTT key and its
  P2P ID.
- **Reachability**: local. The ThroughTek **PPPP** (`cs2p2p`) P2P SDK broadcasts
  a UDP LAN search; a printer on the same segment answers and the session comes
  up in LAN mode (relay/P2P off-LAN). A reply names the printer only by its P2P
  ID, so the cloud list is still needed to name and key it.
- **Control**: local, over the P2P tunnel — **MQTT with AES-CBC payloads**,
  encrypted under the per-device **`secret_key`** (fixed IV `3DPrintAnkerMake`),
  not the DSK. The DSK is the P2P **login** key. A cloud MQTT path carries the
  same format off-LAN; a LAN-direct TLS WebSocket handles file/thumbnail/preview
  transfer.

Store all three per-device credentials by device ID. No route to obtain them
directly from the printer is established.

## Setup and credential flow

The machine-readable version is `setup.methods[].token_flow` in the spec:

1. **Account sign-in** — `POST /v2/passport/login` on the regional host
   (`make-app.ankermake.com` US, `make-app-eu.ankermake.com` otherwise), email +
   **password sealed** with an ephemeral P-256 ECDH exchange against a fixed
   app-embedded server key (AES-CBC, then Base64). Returns `auth_token`,
   `user_id` and the API `domain`. A second factor is an **emailed code** a
   trusted device skips; five failures → cooldown, excess → 24-hour lock. *(The
   seal is the one part confirmed against the live API.)*
2. **List printers** — `POST /v1/app/query_fdm_list` with the `X-Auth-Token`
   header; each entry carries the printer's **`secret_key`** (MQTT key) and
   **`p2p_did`**.
3. **Fetch the P2P key** — `POST /v1/app/equipment/get_dsk_keys` with
   `{station_sns, invalid_dsks}` → per-device **`dsk_key`** (plus `expiration`).
4. **For cloud-MQTT monitoring**, use the selected printer's current Studio
   device/account cache and the CA certificate matching the broker region.

Store, per printer: `secret_key`, `p2p_did` and `dsk_key`. The MQTT username is
`eufy_` + `user_id` and the MQTT password is the account email. A separate
`/v3/pc` `/openapi` key-exchange layer AES-signs bodies on *that* surface only;
the token grab above does not use it — confirmed live by a 401, not a 463.

Once the keys + P2P ID are cached, the cloud is out of the command path; what
stays cloud-dependent is first-time bootstrap, off-LAN control, map/project/AI
("Make It Real") features and firmware. Device sharing and account unbind are
the revocation surfaces. Whether unbind/reset rotates these credentials is
unknown.

### Desktop password protection

The current login page offers `/v2/passport/login` and `/passport/login`,
followed by `/app/muses/passport/quick_login`. The password field is
**reversibly encrypted, not hashed**:

- A persistent client P-256 public point is sent in
  `client_secret_info.public_key`.
- ECDH with the supplied or fallback server public key derives the AES-CBC key.
- The derived key's first 16 bytes are also the IV. Password UTF-8 is encrypted
  with PKCS7 and Base64-encoded, with no random IV prefix in this field.
- The complete login payload then goes through the normal encrypted/signed API
  envelope.

The sibling/live implementation uses an ephemeral client pair and fixed server
key; the current desktop source describes a persistent pair and supplied or
fallback server key, so key lifetime is version-specific. A live throwaway-address check confirmed that the server decrypts this seal (response 26006), and that `query_fdm_list` without the separate key-exchange layer returns 401 rather than 463.

All four captured Studio starts used cached account tokens. No fresh password
grant was captured, so the persistent-pair construction is source-verified only.

### API key exchange and request signing

For the desktop key exchange:

1. Generate a fresh P-256 pair and lowercase-hex-encode the public point.
2. Encrypt those hex ASCII bytes using the environment's static local key and a
   random 16-byte IV. Send `Base64(IV || ciphertext)` as `client_public_key`.
3. Send fresh `X-Key-Ident` and `X-Request-Once` UUIDs and epoch-second
   `X-Request-Ts`.
4. Sign `ts + "+" + nonce + "+" + encryptedClientPublicKey` with
   HMAC-SHA256 using the ASCII static local key.
5. Decrypt the server public key, derive the shared secret, serialize it as 64
   lowercase hex characters, and keep the first 32 as `shareKey`.

For subsequent API requests:

```text
bodyCipher = Base64(randomIV16 || AES-128-CBC(
    hexToBytes(shareKey), randomIV16, requestBody, PKCS7))

X-Signature = lowercaseHex(HMAC-SHA256(
    key = ASCII(shareKey),
    message = ts + "+" + nonce [+ "+" + bodyCipher]))
```

The 16 raw key bytes encrypt request bodies; the 32-character lowercase hex
`shareKey` text is the HMAC key. GET omits `bodyCipher` from the HMAC input even
when a body is present. Empty bodies sign only `ts + "+" + nonce`. Other headers
are `X-Encryption-Info: algo_ecdh` and `X-Replay-Info: replay`; account tokens
remain separate from the HMAC key.

Responses are Base64-decoded and AES-CBC-decrypted with the raw shared key. The
inspected desktop key-exchange, fetch and worker paths do not compare an
application-level response signature before parsing. A native path may differ;
this is not a demonstrated TLS/account bypass and TLS remains required.

The captures contain 645 requests with the expected signature/header shapes,
but no browser `shareKey` was recovered, so their signatures were not
independently recomputed.

## Cloud MQTT telemetry

### Broker and login

| Region codes | Broker | Port |
|---|---|---:|
| US, CA, MX | `make-mqtt.ankermake.com` | 8789 |
| EU, GB, DE, FR | `make-mqtt-eu.ankermake.com` | 8789 |

Use verified TLS and the matching CA. Authentication is:

```text
username   eufy_<user_id>
password   <account email after URL decoding>
client id  pc_macos_AnkerMakeStudio_direct_<user_id>_<12 fresh hex>_<epoch_ms>
keepalive  60 seconds
```

Hex-decode the selected printer's 64-character `secret_key` to 32 bytes for
AES-256-CBC. Do not log or commit it. The broker refuses `#` and `+` wildcard
subscriptions; subscribe to each concrete topic at QoS 0:

```text
/phone/maker/<station_sn>/notice
/phone/maker/<station_sn>/command/reply
/phone/maker/<station_sn>/query/reply
/phone/maker/<station_sn>/change_notice
/phone/user/<user_id>/change_notice
```

After subscribing, publish `{"commandType":1027,"value":0}` in the app frame
format to `/device/maker/<station_sn>/query` to request a complete status push.
`/device/maker/<station_sn>/command` is the separate command topic; this spec
declares no write beyond the read-only 1027 query.

### Frame format

Payloads are AES-256-CBC/PKCS7 with the 32-byte device key and the fixed
protocol IV ASCII `3DPrintAnkerMake`. This IV applies only to cloud MQTT, not
to the browser API or P2P ECDH sessions.

- `MA` carries a little-endian `uint16` final wire length. `MB` carries a
  little-endian `uint32` final wire length, and its header is two bytes longer.
  A builder switching from the 64-byte app header adds 2 to its size
  calculation so the field still equals the final frame length.
- Common marker values are M3=5, M4=1, M6=5 and M7=`0x46`.
- Printer broadcasts use M5=6 with a 24-byte header. App commands require M5=2
  with a 64-byte header containing a zero timestamp, a fresh 37-byte DeviceGUID
  C string and 11 zero bytes. The short form is ignored for queries.
- Packet type `c0` is complete; `c1`–`c3` are fragmented. The reviewed monitor
  accepts complete single frames only.
- Ciphertext starts after the header, is a positive multiple of 16 bytes, and
  is followed by a one-byte XOR checksum of every preceding byte.

Validate magic, exact length, header size, ciphertext width and checksum before
decryption. A singleton reply is a JSON object; batched notices are a list of
objects. Validate each `commandType` rather than merging arbitrary payloads.
The full algorithm and a synthetic ciphertext vector are in
`device-specs/devices/eufymake-e1.yaml` and
`scripts/test_eufymake_e1_spec.py`.

## Local control plane observed on E1

The December sessions used Anker Make Studio 5.2.1 with a V8260 on firmware
4.0.36. Command `ch0`, status `ch2` and file `ch4` are separate. Commands use
`XZYH` framing and a handshake; file data moves in acknowledged 1 MiB blocks.
Most status pushes mirror over both P2P and cloud MQTT.

### Print and maintenance

- `1064`: mode 9 camera bed scan; mode 4 built-in test print (`value:0` start,
  `value:1` stop), with final progress and `image_url`.
- `15000`: mode 1 autofill/scan tar; mode 0 print-job upload, which starts the
  print. Job uploads used `enableEncry:1` on file channel 4.
- Flatbed photo jobs contain an alignment JPEG and 8-bit RGBA PNG at about
  720 dpi. The printer performs the RIP/color separation for this observed
  path. No pre-separated PRN path is asserted.
- `1068` carries `printModel` 200 normal / 124 relief texture, `craft_mode` 0
  normal / 6 relief, `printQuality` 1 standard / 2 high, and `white_offset` in
  millimetres.
- Regular clean `1102`, nine-minute clean `1116`, enhanced clean `1201`,
  45-minute deep clean `1207`, and white-ink recovery `1188`. Cleaning masks
  use `colorSort` order C,M,Y,K,W,G.
- Jog is `1142 {value:{x|y|z: ±N}}`; units remain unconfirmed. `1143` is a home
  candidate only.
- Print completion is `1085 0xFD01030012`, followed by Studio sending `1057
  value:0`, then idle. Cartridge removal reports `1085` codes ending 05 through
  0A in C,M,Y,K,W,G slot order.

A maintenance state can arrive without a command from the local Studio
instance, including work started on another computer.

### Status and telemetry

`1000` reports `{state, step, ext}`. Useful mappings include:

| State/step | Meaning |
|---|---|
| 0/0 | Idle |
| 2/1, 2/2, 2/3, 2/4, 2/6 | Transferring, waiting for Start, paused, printing, priming |
| 4/1, 4/7 | Built-in test print, camera bed scan |
| 5/1, 5/2, 5/23, 5/24 | Regular, nine-minute, enhanced, 45-minute deep clean |
| 5/3, 5/7, 5/9, 5/10, 5/17 | Ink injection, flash clean, moisturizing, automatic deep clean, white recovery |
| 6/1 | Firmware update |
| 7/0, 7/1 | Home candidate, axis jog |
| 8/0, 9/0 | Snapshot, calibration/self-check |
| 10/0 | Cartridge check/removal |
| 13/0, 13/1 | Post-maintenance ink-injection states |

Keep unknown pairs such as 2/5, 2/7 and 8/2 as `Unknown` with their raw values.
One monitor code table calls 2/5 “Preparing print” while its release notes leave
it unknown, so that label is unresolved pending a better capture.

Key fields:

- `1001.progress`: raw 0–10000, scale 0.01%. `time` is remaining seconds and
  `totalTime` elapsed seconds. 100% alone is not completion.
- `1100.ink.leftInk`: per-cartridge estimate in C,M,Y,K,W,G order, scale 0.01%.
  These are software estimates, not a precision physical gauge.
- `expirationTimestamp`: UTC Unix seconds; `distanceExpiration`: days;
  `expired`: 0/1. Saved expiration dates can outlive connectivity.
- `wasteInk.leftInk`: remaining capacity, not fullness; fullness is
  `100 - remaining`. `cleaningRemaining` has no verified physical unit.
- `1105.height`: millimetres. Operation progress commands 1136/1148/1155 use
  whole percentages only with their matching active state.
- `1118.plateType`: 0 absent, 1 Standard, 2 Mini, 3 Rotary.
  `1153.attType`: 0 absent, 1 Mini, 2 Standard, 4 Rotary.
- `1133.light`: 0 off, 1 on. `1045.beep_level`: 0 low, 1 medium, 2 high.
- `1126.time`, `print_time`, `pump_time`: preparation, print and priming
  estimates in seconds.

The independent monitor expires ordinary live fields after 120 seconds without
fresh data or on disconnect. It accepts complete single MQTT frames and does
not reassemble fragmented ones.

## Firmware

The captured V8260 firmware report was **4.0.36**. Studio offered
`ANKER_V8260_RELEASE_4.0.36_0001_20261202_8E6E42_ENCRYPT.bin`, 375,210,400
bytes, MD5 `bf22b2b33c4f3ed9c032e4850920de90`. The package was not downloaded,
decrypted or installed. No package signature analysis, third-party update
procedure, rollback or power-loss recovery claim is made.

## Reset, rebinding and remaining gaps

A new client with an existing DSK/P2P ID can attempt local P2P access without
re-onboarding. Whether that works with the cloud fully blocked was not tested.
Wi-Fi re-provisioning uses the vendor app. Factory-reset steps and their effect
on DSK/P2P credentials are unknown.

Other open items are the ThroughTek probe/reply bytes and confirmed LAN-search
port, P2P IV handling, cloud-MQTT fragmentation, a fresh password/key-exchange
capture, native response-validation behavior, jog units, pre-separated raster,
and the exact relationship between Studio's cached `secret_key` and the
`get_dsk_keys` response on every version.

## References

- [eufyMake product site](https://www.eufymake.com)
- [eufyMake support](https://support.eufymake.com)
- [E1/V8260 user guide (PDF)](https://device.report/m/da4939a0d75317b6ed3f20b08aba01c291473c6b8ffa39b377cbba10029d176d)
- [eufy-ink cloud-MQTT protocol and client](https://github.com/masto/eufy-ink/tree/8c299880bff356b1e817e5fa7bc0f908ab8a025e)
- [E1 Monitor read-only telemetry](https://github.com/deadmeat75/eufymake-e1/tree/2e124c6b5759826bfc0325e298d9834757aa356c)

See `research-notes/eufymake-e1-cloud-login.md` and
`research-notes/eufymake-e1-p2p-control.md` for the clean-room evidence split.
