# eufyMake E1 / AnkerMake M5 / M5C

> **Status**: Identify-only (capture-verified; no independent client driven)
> **Protocol**: Cloud HTTPS/MQTT + encrypted ThroughTek P2P command/file channels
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
| LAN-direct TLS WebSocket | File, thumbnail and preview transfer (reported; an idle E1 has no listener for it) |

- **Enumeration / identity**: cloud. `POST /v1/app/query_fdm_list` after login is
  the only established way to learn a printer's name and its keys.
- **Finding the printer**: broadcast `F1 30 00 00` to UDP **32108**. The printer
  answers with its P2P ID, and the reply comes from its LAN address. No account
  is needed. Confirmed on E1 hardware; see [Finding it on the LAN](#finding-it-on-the-lan).
  Cloud enumeration still supplies the printer name and keys.
- **Reachability**: the ThroughTek **PPPP** (`cs2p2p`) stack supports direct LAN
  and relay sessions. The captured sessions do not establish which route they
  used.
- **Cloud MQTT control/telemetry**: AES-256-CBC payloads use the per-device
  **`secret_key`** and fixed IV `3DPrintAnkerMake`, not the DSK. This key/IV
  applies to cloud MQTT only.
- **Local P2P control**: the DSK authenticates the P2P login. `XZYH` wraps
  encrypted `MA` command frames; `AA BB` carries bulk files. Their numeric
  `commandType` JSON vocabulary is shared with cloud MQTT, but the socket is not
  MQTT and its session/file encryption keys and IVs remain unresolved.

Store all three per-device credentials by device ID. No route to obtain them
directly from the printer is established.

## Finding it on the LAN

1. Open a UDP socket with broadcast allowed. Any source port works; the reply
   comes back to it.
2. Send the four bytes `F1 30 00 00` to port 32108 at `255.255.255.255` and at
   each interface's own broadcast address. Repeat every second for five seconds.
   A probe sent straight to a known printer address is answered too.
3. Keep replies that start with `F1 41 00 14`, one per probe. They come from a
   port of the printer's own, not 32108, so do not filter on the source port.
   The next 20 bytes are the P2P ID:

| Reply bytes | Meaning |
|---|---|
| 4–11 | Prefix, ASCII, padded with NUL (`USPRAKM` on the E1s seen) |
| 12–15 | Number, big-endian |
| 16–23 | Suffix, ASCII, padded with NUL |

For example, `f141001455535052414b4d000001e2404142434445000000` is
`USPRAKM-123456-ABCDE` (invented number and suffix). Match that ID to `p2p_did`
in the account's printer list to get the name and keys.

Checked again on 2026-12-28 with an independent script on the same segment as
an E1. The same check found that an idle E1 listens on one TCP port only, 53,
where a dnsmasq 2.85 resolver answers any LAN client. It announced nothing
over mDNS.

Other PPPP devices, such as cameras, answer the same probe. Keep only IDs that
match `^[A-Z]{2}PRAKM-`. The maker's plastic printers pass too: the ID does not
say which model it is.

This works on the same subnet only.

## Setup and credential flow

The machine-readable version is `setup.methods[].token_flow` in the spec:

1. **Account sign-in** — `POST /v2/passport/login` on the regional host
   (`make-app.ankermake.com` US, `make-app-eu.ankermake.com` otherwise), email +
   **password sealed** with an ephemeral P-256 ECDH exchange against a fixed
   app-embedded server key (AES-CBC, then Base64). Returns `auth_token`,
   `user_id` and the API `domain`. The server may ask for a captcha or an
   emailed code first; see [Sign-in challenges](#sign-in-challenges).
   **Send the headers `App_name: anker_make` and `Model_type: PC`.** Without both,
   the server answers code `10000`, "Failed to request.", before it checks the
   account. *(Confirmed on both hosts, up to the wrong-password answer `26006`; no
   real account was signed in.)*
2. **List printers** — `POST /v1/app/query_fdm_list` with the `X-Auth-Token`
   header; each entry carries the printer's **`secret_key`** (MQTT key) and
   **`p2p_did`**.
3. **Fetch the P2P key** — `POST /v1/app/equipment/get_dsk_keys` with
   `{station_sns, invalid_dsks}` → per-device **`dsk_key`** (plus `expiration`).
4. **For cloud-MQTT monitoring**, use the selected printer's current Studio
   device/account cache and the CA certificate matching the broker region.

### Sign-in challenges

**Captcha.** After several failures the login answers code `100032`. The picture
is in that reply:

```json
{"code": 100032, "data": {"captcha_id": "…", "item": "data:image/png;base64,…"}}
```

Show `item`, then send the login again with `captcha_id` and `answer`. A wrong
answer gives `100033` with a new id and a new picture, so ask again.
`GET /v2/passport/generate/captcha` gives a fresh picture on request.
*(Checked live: the fifth wrong password in a row brought the captcha. The path
without `/v2` is a 404.)*

**Emailed code.** This one looks like success. The code is `0`, but
`data.fa_info.step` is `26052` and `data.auth_token` is only temporary. Ask for
the emailed code and send the login again with `verify_code` in the body and two
more headers: `X-Auth-Token` with the temporary token, and `Country` with the
region code. Leave out a captcha that was already accepted. A trusted device skips
this step. *(From the vendor's web sign-in;
not run with a real account.)*

| Code | Meaning |
|------|---------|
| `26006`, `26108`, `26156` | Wrong email or password, or a password over 20 characters ("Password length error") |
| `26050`, `26123` | Wrong emailed code |
| `26051` | The emailed code has expired |
| `100023` | Too many attempts |
| `26015`, `26105` | Account not activated |
| `26084` | Account locked |

### What to store

Store, per printer: `secret_key`, `p2p_did` and `dsk_key`. The MQTT username is
`eufy_` + `user_id` and the MQTT password is the account email. A separate
`/v3/pc` `/openapi` key-exchange layer AES-signs bodies on *that* surface only;
the token grab above does not use it — confirmed live by a 401, not a 463.

Cached keys are intended to support local P2P operation, and local `.empf`
projects and a restricted AP-hotspot workflow exist. A completely
cloud-blocked cached session has not been verified. First-time bootstrap,
cloud content, off-LAN cloud MQTT, map/project/AI features and firmware remain
cloud-dependent. Device sharing and account unbind are the revocation surfaces;
whether unbind/reset rotates these credentials is unknown.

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
`tests/test_eufymake_e1_spec.py`.

## Local control plane observed on E1

The December sessions used Anker Make Studio 5.2.1 with a V8260 on firmware
4.0.36. Command `ch0`, status `ch2` and file `ch4` are separate. The logging
hooks capture **pre-encryption plaintext/intermediate buffers**, not raw
network datagrams; replaying those records is not a valid client. Structural
checks passed all **6,318** MA frames and all **66** complete AA BB records.

`XZYH 0x3A9C` carries the three-stage handshake, `0x3A99` wraps encrypted MA
frames, and `0x3A98` carries file control. The XZYH header is 16 bytes:
magic, command LE, body length LE, fixed/unknown fields, `chan`, cycling
`sign_code`, inferred response flag and device type. All handshakes report
`ap_open:0`, so they establish no AP-specific behavior or direct/relay choice.

Studio writes use M5=2 with a 64-byte MA header and M6=4; printer reads use
M5=6 with a 24-byte header and M6=5. Every captured MA uses packet type `c0`
and packet number `01 00`. Studio writes carry little-endian epoch seconds;
printer reads have timestamp/variant data. Every frame ends with an XOR
checksum. The MA ciphertext is AES-256-CBC with PKCS7 padding under the
printer's `secret_key` and the cloud-MQTT fixed IV: the cloud frame in another
header (see the next section). File-transfer encryption is not established.

### A LAN session without the vendor's software

On 2026-12-28 an independent client talked to one V8260 over its owner's LAN
with only the stored P2P id and `secret_key`. No DSK, licence or init string is
involved, and nothing goes through the cloud.

1. Send the LAN search and take the `0x41` reply's source port.
2. Send `0x42` with the same 20-byte id to that port every 500 ms until the
   printer sends `0x42` back; echo it once. The session is open.
3. Trade `0xE0`/`0xE1` keepalives about once a second, and acknowledge every
   `0xD0` data message with `0xD1`.
4. To send, seal the JSON as for cloud MQTT, in a 64-byte header beginning
   `MA <len> 01 01 02 04 46 c0 01 00 <epoch seconds LE> <UUID text> <12 zero bytes>`,
   wrap it in `XZYH 0x3A99` with a `sign_code` of your own, and write it to
   channel 0.
5. Read `XZYH 0x3A99` units from channel 2 and open each MA frame with the same
   key and IV. On channel 0 the printer returns a 36-byte all-zero unit with
   your `sign_code` and the response flag set: receipt, not acceptance.

The status query `{"commandType":1027,"value":0}` brings about 27 messages
within two seconds. In that answer `1000` is `{status:{state, step, ext}}`, one
level deeper than the push. `1143 {value:0}` homes and `1142 {value:{x:5}}`
jogs. Neither needed a `userId`.

Three things did not work, and are recorded so they are not retried blind:

- **The printer ends every session on a 15-second cycle.** A session lasts
  until the next tick whatever is happening on it. Reopening is immediate, so a
  client reopens on demand. Either the missing handshake or a P2P stack that
  restarts on that cycle would explain it.
- **The `0x3A9C` handshake.** Sent with a random `taskId`, it makes the printer
  go silent on that session: no reply, no pushes, no keepalive answers.
- **The light and the bed scan.** `1133` reports the light and is not its
  setter in any shape tried; `1105 {value:1}` is ignored. Both got the receipt
  unit and nothing else.

`protocol_details.local_session` in the spec has the exact bytes and timings.

Bulk files use a separate `AA BB` family, not MA fragmentation:

```text
AA BB | type:u8 | index:u8 | pos:u32le | len:u32le | payload | crc:u16le
```

CRC-16/XMODEM (`0x1021`, initial zero, no reflection/final XOR) covers
bytes 2 through payload. Type 01 is normal data, 02 completion, 04 metadata,
80 acknowledgement. Ordinary records total 1 MiB; final chunks vary. All eight
`15000` transfers request encryption (`enableEncry:1`, `encryRatio:10`).
`frameSize:1048690` is a hint, not a literal record size. File/session key
relationships and transfer encryption remain open.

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

### App print-quality limits

The official maximum is **1440 DPI**. Draft, High Quality and Ultra High Quality
are tier labels, while editor `imgQuality` values 100/200/300 are not DPI and
have no established one-to-one mapping to the captured `printQuality` 1/2.
Ultra is limited to supported non-Flat craft modes on the flatbed; do not infer
2880 DPI.

Bidirectional printing offers both, color-only, white-only and unidirectional
output. The vendor claims roughly 20–40% time savings for the both option, with
calibration required before use and after reset/head replacement. Android roll
media, rotary, soft white ink, and unsupported beds/modes/firmware are excluded.
These are vendor UI claims, not measured speed or quality results.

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

## AP hotspot and local projects

The printer can run its own Wi-Fi network, so Studio can print with no other
network. The steps are from the
[vendor's offline-use guide](https://wiki.eufymake.com/en/software/device-management/user-guide-for-offline-use)
and the 5.2.1 apps; this project has not tried them.

1. While online, sign in with an account the printer is linked or shared to,
   and save the projects and content you need as local files.
2. Press the power button on the side **three times quickly**, or turn on AP
   Mode in Studio's Printer Settings. A chime sounds and the status light turns
   **purple**.
3. Join the Wi-Fi network whose name starts with `eufymake`. The password is
   the **last 8 digits of the printer's serial number**. Printer Settings shows
   both.
4. Open the local project in Studio and print. If transfers are slow, switch
   the hotspot to 5 GHz in Printer Settings and reconnect.
5. Press the button three times quickly again to leave AP mode.

Anyone who can read the serial number can work out the password, so do not
publish it. The hotspot is for printing; nothing shows that it can give the
printer your home Wi-Fi details.

Studio's **Offline Mode** is a separate thing: it lets you keep designing
without internet, but does not connect to the printer. Image AI, 3D Texture,
online elements, templates and texture libraries stop working. Save the open
project as a local file as soon as you switch.

Only bound/shared accounts can connect; anonymous hotspot printing is not
established. Cloud content is unavailable in AP mode. Studio can open and edit
local `.empf` projects without the cloud-project login flow, but its
application-to-native WebSocket handoff is not itself a printer protocol.

No AP-mode capture exists. AP addressing and discovery, authentication/framing,
automatic exit, credential expiry and reconnect/synchronization behavior remain
open. Cached-credential startup with every cloud endpoint blocked is also
unverified. Android recommends restoring power within one hour after an outage
longer than 15 minutes to protect the printhead, or following the vendor's
manual printhead-chamber procedure.

## Firmware

The captured V8260 firmware report was **4.0.36**. Studio offered
`ANKER_V8260_RELEASE_4.0.36_0001_20261202_8E6E42_ENCRYPT.bin`, 375,210,400
bytes, MD5 `bf22b2b33c4f3ed9c032e4850920de90`. The public encrypted package is
now preserved with SHA-256
`7bfcbca602dc3e2e03d5eca6a6b6adbab5f47b7be7d25c0e1740b674531be74b`.
It has not been decrypted or installed. No package signature analysis,
third-party update procedure, rollback or power-loss recovery claim is made.

## AnkerMake M5: what differs (maybe)

These facts come from a public client for the older **AnkerMake M5**, last changed in 2024.
We did not test them. Do not send them to an E1, and do not assume that the M5C takes them.

- The client opens a LAN session on UDP port 32108 with only the printer's id and address.
  It needs no key. The printer gives its id in the answer to the search.
- Over the LAN, `commandType` 1000 starts the camera stream and 1003 switches the light.
  Over MQTT the same numbers mean other things: 1003 there is the nozzle temperature.
- A G-code file goes over the LAN in `AA BB` frames. The last frame starts the print.
- The MQTT frame has a 64-byte header with the printer's id, and ends with an XOR byte.

The **M5C** is set up over Bluetooth, and the protocol for that is not known. The app
describes a conversion of the M5C to Klipper. If it works as named, the
Moonraker (`moonraker-klipper-api.yaml`) page probably applies afterwards.

The command numbers and frame layouts are in the spec under
`protocol_details.ankermake_m5`.

## Reset, rebinding and remaining gaps

A new client with an existing DSK/P2P ID can attempt local P2P access without
re-onboarding. Whether that works with the cloud fully blocked was not tested.
Wi-Fi re-provisioning uses the vendor app. Factory-reset steps and their effect
on DSK/P2P credentials are unknown.

Other open items are the ThroughTek probe/reply bytes and confirmed LAN-search
port, P2P session/file key and IV derivation, authenticated encryption,
direct/relay selection, AP setup, cloud-MQTT fragmentation, a fresh
password/key-exchange capture, native response-validation behavior, jog units,
pre-separated raster, and the exact relationship between Studio's cached
`secret_key` and the `get_dsk_keys` response on every version.

## References

- [eufyMake product site](https://www.eufymake.com)
- [eufyMake support](https://support.eufymake.com)
- [E1/V8260 user guide (PDF)](https://device.report/m/da4939a0d75317b6ed3f20b08aba01c291473c6b8ffa39b377cbba10029d176d)
- [eufy-ink cloud-MQTT protocol and client](https://github.com/masto/eufy-ink/tree/8c299880bff356b1e817e5fa7bc0f908ab8a025e)
- [E1 Monitor read-only telemetry](https://github.com/deadmeat75/eufymake-e1/tree/2e124c6b5759826bfc0325e298d9834757aa356c)

See `research-notes/eufymake-e1-cloud-login.md` and
`research-notes/eufymake-e1-p2p-control.md` for the clean-room evidence split.
