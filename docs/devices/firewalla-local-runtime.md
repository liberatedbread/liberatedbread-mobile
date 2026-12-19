# Firewalla Gold / Gold Plus / Gold SE / Purple — local runtime

> **Status**: Identify-only; read-only runtime contract, untested by this project
> **Protocol**: Encrypted HTTP on LAN port 8833
> **Manufacturer**: Firewalla
> **Manufacturer Status**: Active

## Overview and evidence boundary

This page covers only the **post-pairing local runtime** on Firewalla **Gold,
Gold Plus, Gold SE, and Purple**. It documents one read-only encrypted `init`
request and its response handling. It is not a router-control integration, a
BLE provisioning guide, or a claim that a new box can be adopted without the
vendor cloud.

**No hardware was contacted for this spec.** The endpoint, envelope, crypto, and
key-selection behavior come from the pinned public
[`firewalla-local-ha`](https://github.com/ccpk1/firewalla-local-ha/tree/03c90b5a2a7fdc263dca0d5cdf51b5bddad7c22e)
client and tests. That upstream project reports active Gold testing and working
Gold, Gold Plus, Gold SE, and Purple; those are third-party reports, not this
project's hardware verification. Its Gold and Gold Plus captures support the
optional outer `mtype` behavior described below.

Offline continuity is **likely**, not proven. Separate static analysis supports
it only for intact **Gold and Purple** state. It must not be silently broadened
to Gold Plus or Gold SE.

| Model | Runtime evidence | Offline continuity evidence |
|-------|------------------|-----------------------------|
| Gold | Upstream active testing; no project replay | Likely from static cache/reload analysis; no cloud-disabled test |
| Gold Plus | Upstream support report and captures | Unestablished |
| Gold SE | Upstream support report | Unestablished |
| Purple | Upstream support report | Likely from static cache/reload analysis; no cloud-disabled test |

The machine-readable contract and all synthetic vectors are in
`device-specs/devices/firewalla-local-runtime.yaml`.

## Initial setup remains cloud-assisted

First-time setup and reauthentication require the official cloud-assisted
account, full-license, and group-provisioning flow. Complete that flow and
export a client bundle **before** the cloud becomes unavailable. BLE rendezvous
does not replace license issuance or group setup, and this document supplies no
BLE provisioning or app-embedded signing mechanism.

During provisioning, the client uses an ephemeral RSA-2048 private key to
unwrap group key material with RSA-OAEP/SHA-1. That private key is needed only
for provisioning. It is **not** part of the durable runtime bundle and should
not be retained for local requests.

Where possible, validate the read-only local request with the cloud blocked
before relying on it. A successful test applies to that unit and bundle only.
Do not reset or mutate the router to make an untested recovery path work.

## Durable owner bundle

Preserve exactly these six values in encrypted owner storage:

| Field | Runtime role | Publication rule |
|-------|--------------|------------------|
| `host` | Owner-selected HTTP/8833 address | Redact |
| `gid` | Group identifier in the URL path | Redact |
| `eid` | Authorized client identity in `appInfo` | Redact |
| `aid` | Durable account/provisioning context; not sent by this runtime envelope | Redact |
| `license` | Raw QR/box-license UUID retained unchanged for stable box identity and reauthentication; explicitly not the full cloud-issued license object; not sent by this runtime envelope | Redact |
| `symmetric_key` | Selected AES key material | Redact |

All six fields, including `host` and the identifiers, must be redacted by name
from diagnostics and sanitized fixtures, recursively wherever they occur. Do
not publish real bundles, QR/rendezvous data, decrypted owner payloads, key
prefixes, or the provisioning RSA private key. The spec's public fixture uses
`**REDACTED**` for every field; its crypto vectors use newly invented values.

## Pairing, network changes, and reset

Local authorization combines the preserved `gid`/`eid` policy context with the
selected `symmetric_key`. It is not an HTTP bearer token or BLE JWT. There is no
fixed local PIN and no declared BLE pairing route.

For an ordinary address or LAN change, restore reachability to the same intact
box and update `host` if needed. Keep the other five values associated with
that box. Persistent authorization failure calls for cloud-assisted
reauthentication, not a different key guessed at runtime.

**Reset is destructive, not a recovery tool.** Static Gold/Purple analysis
reports that factory reset removes box-side state required by an exported
bundle. The bundle cannot recreate the box key, group record, caches, or cloud
identity. Gold Plus/Gold SE reset effects are not independently established
here. No reset, image-restore, or revocation procedure is included.

## Encrypted local endpoint

Send the read-only request to:

```text
POST http://<redacted-host>:8833/v1/encipher/message/<redacted-gid>
Content-Type: application/json
```

The outer JSON object has two required fields:

- `message`: standard Base64 ciphertext of the compact inner JSON;
- `timestamp`: current Unix time in whole seconds.

The outer `mtype` is optional. Both of these shapes must be supported:

```json
{"message":"<base64-ciphertext>","timestamp":1700000000}
```

```json
{"message":"<base64-ciphertext>","timestamp":1700000000,"mtype":"msg"}
```

Do not confuse outer `mtype` with the mandatory inner `mtype` fields. Upstream
Gold/Gold Plus captures omitted the outer field, while the reviewed app
construction included it; the public workflow reports both are accepted. The
bounded retained-client profile omits it.

App captures also report `rkeyts` with rotation metadata, but the six-field
retained runtime bundle does not preserve that metadata and its client does not
emit `rkeyts`. Do not invent a value or expand the durable bundle. Fresh
rotation-metadata requirements remain an open question.

### Inner read-only envelope

The plaintext is compact JSON with this shape. Values in angle brackets are
placeholders, not fixture credentials:

```json
{
  "mtype": "msg",
  "message": {
    "mtype": "msg",
    "type": "jsondata",
    "msg": "",
    "from": "<client-name>",
    "obj": {
      "type": "jsonmsg",
      "id": "<new-lowercase-uuid>",
      "mtype": "init",
      "target": "0.0.0.0",
      "data": {"get": "0.0.0.0", "includeInactiveHosts": true}
    },
    "appInfo": {
      "deviceName": "<client-name>",
      "appID": "com.rottiesoft.circle",
      "platform": "<client-platform>",
      "timezone": "<client-timezone-or-UTC>",
      "language": "en",
      "version": "1.68.89",
      "eid": "<redacted-eid>"
    },
    "compressMode": 1
  }
}
```

`obj.mtype=init` is the only message type in scope. Do not substitute `get`,
`set`, or `cmd`. Generate a fresh lowercase request UUID and use a stable client
name in both name fields. The `appID` and version are the pinned public
client's protocol constants, not a promise about every official app version.
`aid` and `license` remain preserved but are not inserted into this envelope.

### AES-256-CBC contract

1. Take `symmetric_key[:32]` by text characters and UTF-8 encode it. Require
   exactly 32 bytes; do not Base64-decode it, pad a short key, or truncate the
   encoded bytes.
2. Use AES-256-CBC with a 16-byte all-zero IV.
3. Apply PKCS#7 padding, including a full padding block for aligned plaintext.
4. Standard-Base64-encode the ciphertext only. No salt or IV prefix is added.

The reported box-generated key is 24 random bytes represented as 32 Base64
characters. Those 32 ASCII characters themselves form the AES key. The
construction has no MAC or authenticated-encryption tag, so use a trusted LAN
and validate the decrypted structure rather than assuming ciphertext integrity.

The YAML contains an independently generated request and response known answer
using the invented 32-byte key `firewalla-spec-vector-key-0001!!`, synthetic
UUIDs, and no owner data. Offline tests reproduce and round-trip both vectors
without importing the public client.

## Direct versus rotation key selection

Key selection happens during cloud-assisted provisioning, not as a runtime
error fallback:

1. Require `symmetricKeys[0].key` and RSA-OAEP/SHA-1-unwrap it as the initial
   direct key.
2. If `symmetricKeys[0].rkey` is a nonempty JSON string with a nonempty string
   `key`, unwrap that too and use the rotation plaintext instead. The retained
   implementation therefore unwraps direct first, rotation second.
3. If `rkey` is absent, empty, not a string, lacks a usable `key`, or has
   malformed JSON, retain the direct plaintext. A `ValueError`/`TypeError`
   during rotation parsing/unwrapping also retains it. Valid non-object JSON is
   outside the retained test contract; reject it rather than inventing a new
   fallback.
4. Save only the selected `symmetric_key`, not the provisioning RSA private
   key.

Synthetic tests cover direct-only, rotation-priority, malformed-JSON, and
missing-rotation-key cases with fake unwrap functions and no RSA keys.

## Response and HTTP error handling

For HTTP 200, require a JSON object. A truthy `error` is a protocol failure.
Otherwise require a nonempty encrypted `message`, decrypt it, require a JSON
object with `code == 200`, and return `data`. The bounded identification profile
requires `data` to be an object but assigns no telemetry entities to it.

- **401:** retry the identical outer payload once. A second 401 is an
  authorization error; do not loop or change keys.
- **412:** classify it as temporary local-runtime-not-ready and stop without
  any additional POST after the 412. An initial 412 therefore ends after one
  POST; a 401 followed by a 412 uses the documented retry and ends after two
  total POSTs, with no third POST and no decryption. Do not switch from a
  selected rotation key to the direct key. The retained test describes a new
  pairing not yet accepted; upstream investigation also found wrong key
  selection can cause 412. Persistent failure requires bundle/provisioning
  verification and possibly cloud-assisted reauthentication.
- **Other non-200:** report a protocol error, not a successful encrypted reply.

## What remains unverified

- A project-driven, decrypted code-200 response on each covered model;
- cloud-disabled continuity, including Gold/Purple reboot/cache conditions;
- any offline-continuity claim for Gold Plus or Gold SE;
- fresh `rkeyts` requirements and persistent 412 causes;
- live rekey/revocation behavior and post-reset recovery;
- the broader runtime data model and every mutation.

AP7, Orange, Gold Pro, Purple SE, and other models are outside this document.

## Model manuals and implementation reference

- [Firewalla Gold installation tutorial](https://help.firewalla.com/hc/en-us/articles/360046669734-Firewalla-Gold-Tutorial-Installation#01JWG8Z3FJHAAQFDCHM6Z1VZ4G) —
  Gold Original/Gold Rev B hardware section.
- [Firewalla Gold Plus installation tutorial](https://help.firewalla.com/hc/en-us/articles/360046669734-Firewalla-Gold-Tutorial-Installation#h_01HKX22R93V1B5ZVZGVAJTV9M5) —
  Gold Original and Gold Plus mounting/installation section.
- [Firewalla Gold SE installation tutorial](https://help.firewalla.com/hc/en-us/articles/360046669734-Firewalla-Gold-Tutorial-Installation#01JWG8ZFX5BDV6PVJXC286ABCK) —
  Gold SE hardware section.
- [Firewalla Purple installation tutorial](https://help.firewalla.com/hc/en-us/articles/4406178984467#01JWG7ZPPYJ8X687A0JG1E3QT4) —
  Purple hardware and official app setup.
- [`firewalla-local-ha` at the reviewed revision](https://github.com/ccpk1/firewalla-local-ha/tree/03c90b5a2a7fdc263dca0d5cdf51b5bddad7c22e) —
  public runtime implementation and tests.

The vendor guides document hardware and official setup, not the encrypted
runtime or a cloud-free enrollment bypass. All links were resolved and their
model-specific content checked on 2026-12-02.
