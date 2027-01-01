# Elgato Key Light Air MK.2

> **Status**: Spec available from static analysis; no live owner-PKI handshake replayed
> **Protocol**: BLE provisioning + TLS 1.2 WebSocket JSON-RPC on TCP 9123
> **Manufacturer**: Elgato / Corsair
> **Manufacturer Status**: Active

## Overview

The Key Light **Air** MK.2 (model 20LAM9901, retail SKU 10LAM9901, board 214)
is not part of the [classic Elgato HTTP family](elgato-key-light.md). It uses
BLE to join Wi-Fi and install certificates, then secure WebSocket JSON-RPC for
LAN control. Plain HTTP on the same TCP port is not a fallback.

The similarly named **Key Light MK.2 (board 205)** remains on the classic HTTP
API. Board 205 is outside this page and its machine-readable spec.

The machine-readable specification is
`device-specs/devices/elgato-key-light-air-mk2.yaml`. It is deliberately
`identify_only`: this project's generic consumers do not yet implement the
ordered BLE certificate installer and mutual-TLS WebSocket handler. The spec
records an implementable protocol for a dedicated client, not a claim that the
current generic app can drive the light.

No hardware was driven for this document. Static app and firmware paths are
marked `reported`; acceptance of an owner-generated chain by a live TLS server
remains unverified.

## Hardware and identification

| Property | Value |
| --- | --- |
| Product | Elgato Key Light Air MK.2 |
| Model / retail SKU | 20LAM9901 / 10LAM9901 |
| Hardware board | **214 only** |
| FCC ID | 2AAFM-20LAM9901 |
| Reviewed firmware | 1.1.8.148, bundled with Control Center 1.9.0 |
| Radios | 2.4/5 GHz Wi-Fi, BLE for onboarding |
| Category / hierarchy | `light` + `["light", "led"]` |
| White-point range | 2900–7000 K, carried natively as 143–344 mired |

Browse `_elg._tcp.local.` on TCP 9123 and require all of:

```text
mf=Elgato
dt=214
tls=<present>
```

The normal marker is `tls=CERT_1_VER_EN`. An advanced persistent setting can
change it to `CERT_1_VER_DIS`. The presence of `tls`, not its value, separates
this transport from classic HTTP. Do not rely on a user-renamed instance name.
The default hostname looks like `elgato-key-light-air-mk-2-<4 hex digits>.local`.
TXT `id` is only a discovery hint; after authentication, use
`get.elgato.accessory-info` and its `serialNumber` as the durable identity.

The BLE provisioning service is
`0d27fa90-f0d4-469d-afd3-605a6ebbdb13`. It is advertised for setup and
certificate installation, not steady-state light control. No BLE local-name,
company-id, or OUI matcher is asserted.

## Initial setup

There are two complete onboarding routes in the spec.

### Vendor Control Center route

Use this route when the unmodified vendor app must keep working. Add the light
in Control Center over Bluetooth, select a password-protected WPA/WPA2/WPA3
network, and enter its passphrase. Control Center performs certificate
installation and keeps its separate client private key on the client. Wait for
the board-214 mDNS advertisement before opening WSS.

The reviewed Android flow generates leaves locally. It does not need an
Elgato-cloud certificate-issuance service.

### Independent BLE route with owner PKI

The spec also declares the recovered Wi-Fi credential exchange. In short:
request MTU 512, write `0x04` to the state characteristic, reassemble the scan
results, copy `security_type` from the selected entry, then write one credential
frame containing little-endian lengths, UTF-8 SSID/password and a
CRC-16/KERMIT. Wait for credential receipt (state 6), connection (state 7), and
the four-byte IPv4 address. The spec's table of security-type codes is for
labelling and filtering the list only; the vendor app hides open networks. Do
not guess a network's numeric security type or any unrecovered fields.

Joining Wi-Fi is followed by the advanced owner-PKI stage below. These are
stages of one alternative route, not independent checkboxes.

### Certificate-install characteristics

| Purpose | UUID |
| --- | --- |
| Provisioning service | `0d27fa90-f0d4-469d-afd3-605a6ebbdb13` |
| State | `0d27fb93-f0d4-469d-afd3-605a6ebbdb13` |
| Scan results | `0d27fb94-f0d4-469d-afd3-605a6ebbdb13` |
| Wi-Fi credential | `0d27fb95-f0d4-469d-afd3-605a6ebbdb13` |
| Wi-Fi connect option | `0d27fb9d-f0d4-469d-afd3-605a6ebbdb13` |
| IPv4 address | `0d27fb9e-f0d4-469d-afd3-605a6ebbdb13` |
| Identify (write `0x01` to blink) | `0d27fb9f-f0d4-469d-afd3-605a6ebbdb13` |
| Certificate segments | `0d27fb9b-f0d4-469d-afd3-605a6ebbdb13` |
| Certificate command/status | `0d27fb9c-f0d4-469d-afd3-605a6ebbdb13` |

## Pairing and local authorization

WSS normally requests a client certificate chaining to the CA installed in the
light. Keep the client's private key in client secret storage and validate the
server chain against a deliberately configured trust anchor. Do not disable
server-certificate verification to make a connection succeed.

This is application-layer authorization, not proof of a BLE bond. BLE bonding
and the exact state/window in which certificate installation is accepted have
not been audited. No per-client revocation list is documented.

## Advanced: replace the PKI with an owner CA

**Compatibility cost:** the unmodified vendor app trusts only its own root.
After an owner-CA server chain is installed, that app will not trust the light.
An owner controller with the new root and client chain is required. Whether a
factory reset restores the vendor PKI is unknown. Do not begin without
attending the light, confirming board 214, accepting that cost, and securely
retaining owner-generated recovery material.

Never extract or reuse an Elgato private key or intermediate signing asset.
Generate a root CA, matching server leaf/chain and server private key, and a
separate client chain/key locally. The three device blobs must be coherent:

1. `CACR`: owner root CA PEM;
2. `SRVC`: server leaf followed by its required chain in PEM form;
3. `TLSK`: private key matching the server leaf, in PEM form. The reviewed
   vendor flow uses PKCS#8; acceptance of every other key encoding is unknown.

Exact owner-certificate acceptance requirements are **not** established. EKU,
key usage, validity, curve, signature algorithm, and chain depth must be tested
on hardware rather than inferred from vendor-generated leaves.

### State and order rules

1. Write ASCII `CMD_INIT` to the command characteristic and read exactly
   `ACK_READY`. A `NAK`, different reply, or timeout aborts.
2. Send `CACR`, then `SRVC`, then `TLSK` to the segment characteristic. Do not
   reorder or duplicate types.
3. Write `CMD_INST_STATE` only after all three streams finish. Poll-read for
   exactly `ACK_SRVC_1_CACR_1_TLSK_1` for up to 30 seconds.
4. Treat any `NAK` or zero status bit as failure and enter `aborted`. Stop
   writing; do not issue `CMD_INIT` directly from that state. Disconnect BLE,
   which is the only `aborted` → `closed` transition, then start a fresh
   attended installation session with a new `CMD_INIT`. No resume operation is
   documented.
5. Test a fresh WSS handshake with the owner root and separate client chain.
   The final ACK proves framed storage, **not** live TLS acceptance or immediate
   certificate reload.

### Blob header and segmentation

Every blob is preceded by this 12-byte little-endian header:

| Offset | Size | Field |
| ---: | ---: | --- |
| 0 | 4 | ASCII type interpreted as a little-endian tag: `CACR`, `SRVC`, or `TLSK` |
| 4 | 4 | File size in bytes, excluding the header |
| 8 | 2 | CRC-16/KERMIT of the exact file bytes |
| 10 | 2 | CRC-16/KERMIT of header bytes 0–9 |

The corrected firmware review found a 1 MiB overall reassembly ceiling and a
stricter `0xFF0` (4080-byte) bound per blob. Implement the stricter limit and
reject empty blobs.

Segment the entire `header || file` stream into at most 242-byte payloads. Each
GATT write is:

```text
[len = payload_bytes + 2][sequence | final_flag][payload]
```

Sequence numbers start at zero. The payload offset is
`(sequence & 0x7f) * 242`; set `0x80` only on the final write. Thus a full write
has `len=244`, and a final 82-byte payload has `len=84`. Require contiguous
sequences, exact total length, one final flag, and both CRCs. Use writes with
response and send the next chunk from the previous write's completion callback;
there is no 100 ms per-chunk sleep in the reviewed implementation.

CRC-16/KERMIT uses reflected polynomial `0x8408`, initial value zero, and no
final XOR. Start at zero, XOR each input byte into the low eight bits, then run
eight reflected shifts, XORing `0x8408` after a shift when the old low bit was
one. Store the resulting 16-bit value little-endian. The standard check input
`123456789` produces `0x2189` (wire bytes `89 21`).

The spec contains a two-write synthetic vector and
`tests/test_elgato_key_light_air_mk2_spec.py` independently checks the CRC,
header, segmentation/reassembly, corruption rejection, and install state/order
rules using only the Python standard library for the protocol transcription.
The vector is deliberately not a certificate or key.

## WSS control

Connect to `wss://<device-ip>:9123/` with TLS 1.2 and the appropriate client
chain. A public session report found the light offering only the ECDHE-ECDSA
CBC-SHA cipher family (`ECDHE-ECDSA-AES256-SHA` was negotiated), so an OpenSSL 3
client must lower its security level for this connection (`@SECLEVEL=0`) or the
handshake fails. Plain HTTP connects and is then closed without a reply.

Requests are JSON-RPC 2.0 text frames:

```json
{"id":"00000000-0000-4000-8000-000000000001","jsonrpc":"2.0","method":"get.elgato.lights","params":{}}
```

`id` is a **string**, not a numeric JSON value. The example UUID is invented
and is not a credential. Serialize requests, match `result` or `error` to that
string, and tolerate `notification.elgato.*` messages between requests and
replies. Error `-32600` means invalid request and `-32601` method not found.

`put.elgato.accessory-info` renames the light, and
`get.elgato.lights.settings` / `put.elgato.lights.settings` read and write
power-on defaults, fade times, presets and indicator LEDs.

The documented CCT methods are `get.elgato.accessory-info`, `get.elgato.lights`,
`put.elgato.lights`, and `post.elgato.identify`. On/off, brightness, and white
point writes include `numberOfLights: 1` and all three current fields. Read
`get.elgato.lights` first and carry the latest values forward; do not assume the
classic HTTP API's partial-write semantics work over WSS. Brightness is 3–100%
in the controls, while actual optical output can be capped by USB-C input
power. White point stays in mireds.

## Advanced: disable persistent client verification

An already authorized client can request:

```json
{"id":"00000000-0000-4000-8000-000000000001","jsonrpc":"2.0","method":"put.wss-server","params":{"client_verify_enable":0,"idleTime":30,"pingInterval":30}}
```

All three parameter fields are required because the firmware reads each numeric
value. `idleTime: 30` and `pingInterval: 30` are the app serializer's defaults;
do not send a one-field `client_verify_enable` map.

This is an **advanced, attended** operation. Static code shows that zero is
persisted, WSS initialization then skips loading the client CA, and mDNS uses
`CERT_1_VER_DIS`. It does not prove that an already-listening server reloads
immediately. An attended `post.elgato.restart` or power cycle may be needed.
Confirm the new mDNS marker and the absence of a client-certificate request on
a fresh handshake before relying on it.

Keep server-chain verification enabled. Restore with the complete map using
integer `1`:

```json
{"id":"00000000-0000-4000-8000-000000000001","jsonrpc":"2.0","method":"put.wss-server","params":{"client_verify_enable":1,"idleTime":30,"pingInterval":30}}
```

Then verify `CERT_1_VER_EN` and a client-certificate request after any required
restart. Neither operation is bound to a default entity.

## Restart, reset, and firmware

`post.elgato.factory-reset` is an advanced attended command.
`post.elgato.restart` is an ordinary one, but it drops every connection:
send it once with the light attended and wait for rediscovery. Reset's effect on Wi-Fi, installed certificates, and
`client_verify_enable` is unknown; do not promise that vendor trust returns.

Firmware upload is documentary rather than a claimed end-to-end uploader:

1. `put.elgato.firmware-update.prepare` with the complete image size;
2. binary WebSocket frames of `[offset u32 LE][up to 8192 image bytes]`;
3. `post.elgato.firmware-update.execute` only after every chunk is genuinely
   acknowledged.

The per-chunk binary reply is unknown. Board-214 signature/slot/downgrade
acceptance and interrupted-update recovery are also unverified. The analyzed
image has the family container and OTA1 marker, but that does not establish
acceptance of another image. No firmware or signing material is distributed.

## Factory reset and rebinding

No physical reset timing or in-place router-change flow is asserted. The
authenticated remote factory-reset method above is documented with unverified
restoration semantics. Whether a user must reset to reopen BLE provisioning is
also unknown. Use the vendor-documented BLE onboarding route when offered and
never assume `CMD_INIT` is accepted outside its permitted window.

## Remaining verification work

- Complete an owner-CA/server/client handshake and map certificate-profile
  requirements.
- Test verification disable immediately and after restart, including mDNS and
  `CertificateRequest`.
- Establish the BLE bonding and certificate-install window, server-chain
  behavior after Android versus desktop onboarding, and reset restoration.
- Capture firmware chunk replies and establish signature and recovery rules.

## References

- [Vendor Key Light Air MK.2 controls guide](https://help.elgato.com/hc/en-us/articles/48887924096273-Key-Light-Air-MK-2-Controls) — model-specific operating instructions
- [Vendor Key Light Air MK.2 Wi-Fi pairing](https://help.elgato.com/hc/en-us/articles/48853135365393-Key-Light-Air-MK-2-Pairing-to-WIFI)
- [Vendor Key Light Air MK.2 technical specifications](https://help.elgato.com/hc/en-us/articles/48851735455761-Elgato-Key-Light-Air-MK-2-Technical-Specifications)
- [matterbridge-elgato TLS discovery boundary](https://github.com/passtas/matterbridge-elgato/blob/main/src/elgato/unsupported.ts)
- [Independent stock-mTLS session report](https://github.com/raine/Lolgato/issues/14)
- [Classic Elgato Key Light HTTP family](elgato-key-light.md)
