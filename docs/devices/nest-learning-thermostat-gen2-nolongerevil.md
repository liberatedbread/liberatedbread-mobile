# Nest Learning Thermostat Gen 2 — NoLongerEvil v7 host server

> **Status**: Identify-only documentary spec; untested against hardware
> **Protocol**: Wi-Fi, thermostat-initiated HTTP/JSON, v7 bucket dialect
> **Integration**: Owner-run host-server profile only; no consumer HVAC controls
> **Manufacturer**: Nest Labs
> **Manufacturer Status**: Unsupported legacy cloud/device generation

!!! warning "Experimental software — not for heating- or cooling-critical use"

    NoLongerEvil is experimental/testing-phase software. Its upstream warning says
    not to use it on a thermostat critical for heating or cooling: modification
    may brick the device or cause unexpected behavior. Proceed only with a backup
    thermostat or if the unit can remain non-functional during testing. This
    document provides **no firmware installation or recovery procedure**.

## Scope and evidence boundary

This profile covers only a **Nest Learning Thermostat Gen 2 already running the
documented NoLongerEvil (NLE) network-layer modification**, communicating with an
owner-run host using the **v7 objects-array dialect**. The machine-readable
contract is
[`nest-learning-thermostat-gen2-nolongerevil.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/nest-learning-thermostat-gen2-nolongerevil.yaml).

The bounded surface is:

- entry/service discovery with explicit-port URLs;
- physical entry-key pairing and unknown/pending/paired enforcement;
- v7 subscriptions and timestamp-only synchronization;
- device-to-server read-only state PUTs and value-free success/CAS receipts;
- bucket metadata listing without values, plus a small read-only sensor/state set.

**Direction matters.** The thermostat is the HTTP **client**. It calls the host;
these are not routes to probe on the thermostat. NLE's device API normally listens
on the **server's** TCP port 8000; the NLE Home Assistant add-on publishes it on
host port 9543 by default. Keep plain HTTP on a trusted owner-controlled
LAN and do not forward it to the Internet.

The evidence is a pinned community protocol reference, NLE's public self-hosted
server/documentation, and the completed credential/protocol audit. No thermostat
was contacted, no device password was used, and no packet capture exists here.
Wire facts are therefore **reported**, not project-confirmed hardware behavior.
Loopback tests prove only that an independent implementation can follow this
document with synthetic data.

### Explicit exclusions

This profile does not cover or claim:

- stock-firmware DNS/TLS redirection, trust material, CA pinning, or a proven
  non-reflash route;
- Gen 1, v3/userland 4.3.3, or any other thermostat generation/dialect;
- firmware flashing, bootloader/kernel installation, recovery, or model switching;
- **any setpoint, mode, fan, schedule, or other HVAC write**;
- weather, log upload, pro-info, OTA, the NLE settings API, or NLE control API;
- a ready-made consumer host integration (`integration: identify_only`).

No Basic-auth password is described as cloud-issued, per-device, or unrecoverable.
The serial and pairing tier are sufficient for this host authorization model;
password provenance remains unresolved and no credential extraction is needed.

Two facts deliberately remain open: the **exact stock path suffix** a Gen 2/v7
client appends to `transport_url`, and whether a particular entry request carries
**`Diamond-*` or `Display-*`** in its `model` field. NLE's accepted routes and the
reported examples below do not settle either question.

## Setup and discovery

Start only after the documented NLE modification and server URL configuration are
already present. Run the host at a fixed owner-known address with an **explicit
port**, persistent ownership/bucket state, and pairing enforcement enabled. Do
not change firmware or the thermostat's model string to reach this profile.

The thermostat begins with a form-urlencoded `POST /nest/entry` (NLE also accepts
GET and normalizes legacy `/entry`). Requests carry HTTP Basic identity and
`X-nl-protocol-version: 1`. The usual username shape is
`d.{serial}.{suffix}`; NLE takes the serial from the second dot-segment and also
has documented fallback identity headers/query/path sources. Treat the serial as
opaque and never publish an owner's serial, MAC, or password.

| Form field | Host treatment |
|---|---|
| `reset` | Opaque device reset reason |
| `mac` | Twelve hexadecimal digits; redact real values |
| `model` | Opaque metadata; `Diamond-*` versus `Display-*` unresolved |
| `request_id` | Device-monotonic request ID, not an authorization token |
| `software_version` | Reported userland version, not proof of compatibility by itself |
| `wireless_reg_domain`, `backplate_model` | Optional metadata |

A synthetic entry form looks like this (the MAC is RFC documentation-range and
the model value is an example, not a matcher):

```text
reset=FALSE&mac=00005E005301&model=Diamond-2.6&request_id=1&software_version=5.9.3-5&backplate_model=Backplate-2.1
```

NLE's entry response supplies `czfe_url`, `transport_url`,
`direct_transport_url`, `passphrase_url`, `ping_url`, `pro_info_url`,
`weather_url`, `upload_url`, `software_update_url`, `server_version`, and
`tier_name`. The transport/czfe/direct URLs point at `/nest/transport` in the
reviewed implementation. `software_update_url` is empty. Auxiliary services are
outside this profile even when their discovery URLs are present.

Every nonempty URL must include its port. For example, using the documentation
address `192.0.2.50` rather than a real server:

```json
{
  "transport_url": "http://192.0.2.50:8000/nest/transport",
  "passphrase_url": "http://192.0.2.50:8000/nest/passphrase",
  "software_update_url": "",
  "server_version": "1.0.0",
  "tier_name": "local"
}
```

The community reference reports stale-port and WoWLAN keepalive problems when
the port is omitted. There is no mDNS, SSDP, broadcast, hostname, OUI, or
open-port matcher in this profile: the host discovers the thermostat only when
the correctly preconditioned device initiates entry.

## Pairing and authorization

Set `REQUIRE_DEVICE_PAIRING=true`. Open mode is not this profile. The host's
three tiers are load-bearing:

| Tier | Meaning | Subscribe | Device-to-host PUT |
|---|---|---|---|
| **Unknown** | No owner and no active unclaimed entry key | **401** when pairing is required | **401**, no merge |
| **Pending** | Active unexpired unclaimed key, no owner | 200, restricted pending/default pairing state; no owner user bucket | 200 `{"objects":[]}`, deliberately **not merged** |
| **Paired** | Ownership record for the parsed serial | 200, full bounded read-only subscription plus pairing buckets | 200, accepted read-only merge with value-free receipts |

Entry and passphrase remain reachable for unknown devices so they can become
pending. **Do not repeat the older blanket “never return 401” advice.** It does
not describe NLE's pairing-required middleware.

NLE's `GET /nest/transport/device/{serial}` metadata route is a narrow exception:
the middleware does not gate it like transport POSTs, and it returns only
revision/timestamp/key. It never returns `value` and is not full transport
authorization or a bucket-state dump.

### Entry-key lifecycle

1. The device requests `GET /nest/passphrase`.
2. The host returns the same unexpired, unclaimed key on every poll:

   ```json
   {"value":"ABC1234","expires":1786054800000}
   ```

   `value` is seven alphanumerics, displayed as `XXX-XXXX`. `expires` is a JSON
   **number** of Unix epoch milliseconds. **Initial issuance** must provide at
   least 30 minutes. Pinned NLE then returns the same unexpired key on every poll,
   including its final 30 minutes, and generates a fresh key only once the old one
   has expired. Near-expiry polls therefore need not satisfy the initial lifetime.
   This inherited late-life behavior does not prove that a real Gen 2 accepts a
   near-expiry pairing claim; that remains an open question.
3. The serial is now pending. NLE may also create the pending pairing dialog and
   a default structure bucket; neither establishes ownership.
4. The owner physically reads the thermostat screen and claims the matching key
   in the NLE owner/admin interface. That separate admin API is not declared here.
5. Once an ownership record exists, subscribe includes `user.{uid}` with
   `{"name": uid}` and `structure.{sid}` with a name and the serial in `devices`.
   The **user bucket's `name` completes pairing**; the structure bucket alone does
   not.

No link-layer bond is created. Owner-record administration, unpairing, and a
thermostat factory reset are separate operations outside this profile.

## v7 subscriptions

The bounded subscribe request uses the objects array:

```json
{
  "chunked": true,
  "session": "loopback-session-0001",
  "objects": [
    {
      "object_key": "device.02AA0EXAMPLE0001",
      "object_revision": 0,
      "object_timestamp": 0
    }
  ]
}
```

`session` is device-scoped and reused; do not use it as a subscription key. A
`value` accompanied by revision and timestamp zero is an inline device-to-host
update. This profile accepts only its declared read-only fields.

NLE accepts the direct route above and `/nest/transport/{version}/subscribe`,
including v7. Those accepted server routes are **not evidence** that stock v7
firmware appends `/v7/subscribe`; the exact stock suffix still needs a capture.

### Response framing and timing

A response contains complete JSON documents of the form
`{"objects":[...]}`. Inside every object, serialize members in this order:

```text
object_revision, object_timestamp, object_key, value
```

Revision and timestamp **must precede the key** or the device may silently ignore
the update. For `chunked: true`, use HTTP chunked transfer and send headers
immediately. Relevant headers are:

| Header | Meaning |
|---|---|
| `X-nl-suspend-time-max` | Seconds; NLE configuration accepts **5–350**, while the community reference's recommended device profile is **250–350**; default 300 |
| `X-nl-service-timestamp` | Host Unix epoch milliseconds |
| `X-nl-defer-device-window` | Optional device PUT defer window in seconds |
| `X-nl-disable-defer-window` | Optional defer suppression, maximum 3599 seconds; not needed here |

After data, NLE batches further chunks for up to three seconds, below the
reported five-second device inter-chunk close timer. With no data it holds the
connection, then closes at `suspend_time_max - 10` (290 seconds by default)
without a normal empty-JSON “tickle.” Keep the connection below the roughly
360-second second-subscribe boundary and disable server TCP keepalive probes.
A non-chunked response must arrive within seven seconds. These are reported
device timings; loopback tests do not validate sleep/wake hardware behavior.

### Timestamp-only synchronization

`object_timestamp` is the sole sync authority. `object_revision` is for CAS and
change detection, **not a tiebreaker**. Apply these rules in order:

| Server timestamp | Client timestamp | Action |
|---:|---:|---|
| Any, including 0 | 0 | Return server bucket for resync (zero/zero included) |
| 0 | Nonzero | Send nothing; host has no data |
| Greater than client | Nonzero | Push server bucket |
| Equal, nonzero | Equal, nonzero | Already synchronized, regardless of revisions |
| Less than client | Nonzero | Do not push; merge only an allowed inline read-only value |

The zero/zero result follows NLE's deliberate client-zero-first ordering: it is
a resync of an empty placeholder, not an ordinary equal-nonzero comparison.

## Device-to-host PUT and receipts

`POST /nest/transport/put` accepts an objects array or bucket-keyed inline fields;
NLE also accepts `/nest/transport/{version}/put`. This is **device-originated
state ingestion**, not a host control channel. Only the read-only fields below
are in scope.

Before CAS or merge, accept only exact `device.{serial}` and `shared.{serial}`
keys and their declared per-bucket fields. Reject an entire object if its key is
unrelated or any value field is undeclared, even when other fields would be
valid. A bucket-keyed outer key must equal its member `object_key`. Rejected
objects produce no receipt and no mutation. Inline-subscribe updates use the same
allowlist before merging.

`base_object_revision` is informational. `shared.{serial}` may carry
`if_object_revision`: if it differs from the current server revision, reject only
that bucket, continue processing other buckets, and return the server's current
metadata. For an accepted delta, shallow-merge fields. Increment revision and
timestamp only when the merged value changes; duplicate PUTs preserve both.

For example, a synthetic accepted sensor delta and a conflict use only read-only
state:

```json
{
  "session": "loopback-session-0001",
  "objects": [
    {
      "object_key": "device.02AA0EXAMPLE0001",
      "base_object_revision": 7,
      "value": {"current_humidity": 47, "battery_level": 3.91}
    },
    {
      "object_key": "shared.02AA0EXAMPLE0001",
      "if_object_revision": 3,
      "value": {"current_temperature": 21.25, "hvac_heater_state": true}
    }
  ]
}
```

If the device bucket advances to revision 8 and shared is already at revision 5,
the response is:

```json
{
  "objects": [
    {
      "object_revision": 8,
      "object_timestamp": 1786051204000,
      "object_key": "device.02AA0EXAMPLE0001"
    },
    {
      "object_revision": 5,
      "object_timestamp": 1786051203100,
      "object_key": "shared.02AA0EXAMPLE0001"
    }
  ]
}
```

**Every success and CAS-conflict receipt contains exactly
`object_revision`, `object_timestamp`, and `object_key`—never `value`.** A returned
value is treated as authoritative by the thermostat and can overwrite newer local
state or clear retry state. Do not piggyback unrelated buckets, add `updatedAt`,
or notify long-poll subscribers as a side effect of PUT.

## Read-only bucket state

The initial retained value vocabulary is deliberately small:

| Bucket field | Type/unit | Meaning |
|---|---|---|
| `device.{serial}.current_humidity` | Number, % | Current relative humidity |
| `device.{serial}.battery_level` | Number, V | Current battery voltage |
| `device.{serial}.leaf` | Boolean | Current Leaf indicator |
| `shared.{serial}.current_temperature` | Number, °C | Measured temperature |
| `shared.{serial}.hvac_heater_state` | Boolean | Heat currently active |
| `shared.{serial}.hvac_ac_state` | Boolean | Cooling currently active |
| `shared.{serial}.hvac_fan_state` | Boolean | Fan currently active; not a fan command |

Absent fields are unavailable, not zero or false. No target temperature, target
mode, fan timer, schedule-day, or setter binding is declared.

Bounded subscribe independently enforces the same boundary instead of trusting
ingress alone: skip every unrelated stored bucket and skip an exact bucket whose
stored value contains any undeclared field. Pre-existing or injected
`target_temperature`, `fan_timer_timeout`, schedule, or other out-of-scope values
must never be republished. The pairing `user`/`structure` buckets are a separate,
explicit lifecycle exception, not thermostat sensor state.

`GET /nest/transport/device/{serial}` lists the host's bucket descriptors for
bootstrap/reconnect. NLE also handles
`/nest/transport/{version}/device/device.{serial}` and legacy transport GET
aliases. Every object in that response again contains only revision/timestamp/key,
with no `value`. The exact stock GET suffix is an open question.

The public implementation notes that a device may send only deltas after a server
change. Do not reboot or factory-reset a thermostat merely to manufacture a full
upload; that is outside this read-only profile.

## Control, outside this profile

The profile above is read-only. `protocol_details.outside_this_profile` also
records how the community reference and the NLE server control a thermostat, so
that the facts can be found. Nobody on this project has tried them.

| Use | Bucket | Field |
|-----|--------|-------|
| Set temperature, °C | `shared.{serial}` | `target_temperature`, or `_low` and `_high` in range mode |
| Mode | `shared.{serial}` | `target_temperature_type` |
| Fan timer | `device.{serial}` | `fan_timer_timeout`, Unix seconds |
| Eco | `structure.{structure_id}` | `manual_eco_all`, `manual_eco_timestamp` |
| Schedule | `schedule.{serial}` | the whole object |

These values run real heating and cooling. A wrong one can freeze pipes or
overheat a home. Send only the fields that change. Two sources disagree on the
numbers of `touched_by`. Older firmware (4.3.3) uses protocol v3, which is laid
out differently.

## Factory reset and rebinding

Factory-reset applicability and effects are **unknown** for this bounded work.
Deleting a host ownership record is not asserted to reset the thermostat, its
Wi-Fi, or its NLE configuration. No reset or firmware recovery procedure is
provided.

This profile also declares no in-place Wi-Fi/server reconfiguration operation.
Keep the host address and port stable. If they must change, use the separately
documented NLE network-settings flow outside this profile rather than assuming a
factory reset or altering the model field. No claim is made that those are the
only possible rebind routes.

## Offline verification

`tests/test_nest_learning_thermostat_gen2_nolongerevil_spec.py` starts a
standard-library HTTP server on `127.0.0.1` with an ephemeral port and loads:

- `tests/fixtures/nest-gen2-nolongerevil/entry.json`
- `tests/fixtures/nest-gen2-nolongerevil/subscribe.json`
- `tests/fixtures/nest-gen2-nolongerevil/put.json`
- `tests/fixtures/nest-gen2-nolongerevil/pairing.json`

It exercises real loopback entry/passphrase/subscribe/PUT/GET calls, all three
pairing tiers, stable initial and near-expiry key polling, exact-expiration
renewal, chunked member order, zero/equal timestamp cases, accepted and
CAS-conflict receipts, duplicate PUT stability, metadata-only reads, and NLE's
versioned aliases. Negative objects-array, bucket-keyed, inline-subscribe, and
pre-tainted-storage cases prove that forbidden fields and unrelated buckets are
not merged or pushed; a safe inline case proves declared state still passes.
Serials are invented as `02AA0EXAMPLE0001`–`02AA0EXAMPLE0003`; the entry MAC is
documentation-range `00:00:5E:00:53:01`. No external network or thermostat is
contacted.

## Open questions

A future consented Gen 2/5.9.x capture against a logging NLE server is still
needed to establish:

- the exact stock subscribe/PUT/metadata path suffixes;
- `Diamond-*` versus `Display-*` in the entry model field;
- actual v7 Basic-auth username variants and `x-nl-weave-device-id` presence;
- the full first-boot bucket inventory and field units;
- real sleep/wake, reconnect, offline queueing, and low-battery behavior;
- whether a real Gen 2 accepts pairing during a key's final 30 minutes and how it
  behaves at the exact expiration boundary; NLE's reuse/renewal behavior alone
  does not establish device acceptance.

Credential issuance/uniqueness/recovery, stock trust material, non-reflash routes,
factory-reset effects, and rebind persistence also remain unresolved. Any later
capture must redact owner-specific serials, MACs, addresses, and credentials.

## Manuals, support, and protocol sources

- [Official Nest Learning Thermostat 2nd gen installation guide (PDF)](https://storage.googleapis.com/support-kms-prod/boGcKCWL27iRfzxAvpa8HAw1yTV7vLOjvky8)
- [Official Nest Learning Thermostat 2nd gen welcome guide (PDF)](https://storage.googleapis.com/support-kms-prod/eotsNXyNM9LcSgMdWoHNCzyfjmd2xjYulFbF)
- [Google: download documents included with your thermostat](https://support.google.com/googlehome/answer/9373007)
- [NoLongerEvil introduction and experimental-software warning](https://docs.nolongerevil.com/introduction)
- [NoLongerEvil self-hosted server — pinned evidence revision](https://github.com/codykociemba/NoLongerEvil-SelfHosted/tree/bca8781012639c1cefc4a08c103fc892158fb630)
- [Community Nest device-to-server protocol reference — pinned revision](https://github.com/cjserio/nest-thermostat-protocol-docs/tree/932286f92b50b9f727313b9c87fd3eaa142ea900)
