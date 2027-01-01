# eufy Robot Lawn Mower E15 / E15 Solo (T2880/T2880B)

> **Status**: Spec Available — identify-only until a dedicated handler exists
> **Protocol**: Wi-Fi LAN, Tuya 3.5 over TCP 6668
> **Manufacturer**: eufy / Anker Innovations (active)
> **Machine-readable spec**: `device-specs/devices/eufy-mower-e15.yaml`

## Scope and evidence

This entry covers only the original **E15 and E15 Solo, T2880 and T2880B**. It
does not cover E18/T2801 or E15 Gen 2/Pro T280L. It deliberately excludes maps,
cloud-only work parameters, GPS/anti-theft, OTA, boundary-wire/RTK protocols,
BLE/offline provisioning and runtime GATT control.

The DP schema and command semantics come from the community
[`ha-eufy-e15`](https://github.com/Thomvanoorschot/ha-eufy-e15) integration,
whose author reports hardware testing. **This project has not driven a mower.**
Independent checks here are offline only: a synthetic Tuya 3.5 frame, GCM
tamper rejection and synthetic DP 107/108 payloads. The spec remains
`testing.status: untested` and its device-specific facts remain `reported`.

The catalogue entry is `identify_only`: there are no generic entities or
one-tap commands. A consumer needs a dedicated encrypted-session, strict-DP and
mower-safety handler. That handler starts **observe-only** and requires a
separate owner opt-in before any write.

## Safety first

The [official 34-page E15/E15 Solo/E18
guide](https://salesforce-knowledge-download.s3.us-west-2.amazonaws.com/000024835/en_US/000024835.pdf)
was retrieved and reviewed. It identifies E15/E15 Solo as T2880 and documents
blade and bystander warnings, physical STOP, app onboarding and app reset.

- Keep people, pets and obstacles off the lawn.
- Start, resume and dock require direct observation and immediate access to the
  mower's physical **STOP** control. They are attended operations.
- Pause is an ordinary safety control, but only while the derived state is
  mowing.
- **Dock is not stop-in-place.** DP 1=false ends the task and drives home. No
  established LAN stop-in-place write exists; DP 3 is reported ignored and must
  never be substituted for dock.
- A successful socket write does not prove actuation. Require subsequent valid
  DP reports and never blindly retry an uncertain actuation.

## Setup, reset and rebinding

1. Install the official **Anker eufy** app, open the owner account and add the
   mower as a lawn mower. The official guide calls for a 2.4 GHz wireless
   network. Complete the in-app onboarding; this spec does not reimplement its
   BLE/AP provisioning.
2. Obtain the device ID and 16-character local key once with the externally
   maintained [`get-local-key.sh`
   bootstrap](https://github.com/Thomvanoorschot/ha-eufy-e15/blob/88585f35e7c623d807621a744eec1c38a6355c71/tools/get-local-key.sh).
   Review it before using it with an account. It performs eufy/Tuya cloud
   calls. Its shared application credentials are intentionally **not**
   transcribed here.
3. Reserve the mower's address in DHCP, confirm the exact model manually, and
   supply the host, device ID and key to the dedicated client. There is no
   safe automatic matcher: TCP 6668, a Tuya beacon or battery DP 8 does not
   identify an E15.
4. Start observe-only. Enable control separately only after the safety gates
   below are implemented.

**Export the credentials first.** Store the host, device ID and local key
somewhere safe while the cloud still works and before any re-pair or reset. The
vendor app keeps its copy in keystore-protected storage with platform backup
disabled, and recovering the key from app files alone is unproven.

The app factory-reset route is in the mower's settings under Advanced Settings,
as documented in guide section 3.1. It is marked unverified by this project.
Reset clears user data and is not a way to stop a mower. Re-pairing changes the
local key, so retrieve and install the new key afterwards.

The 78-page E15/E18 user manual (section 4.1) also documents panel button
holds. This project has not tried them, and the manual does not state the
starting power state or what confirms either reset:

| Hold together | Time | Effect |
|---------------|------|--------|
| Start + Power | 5 seconds | Restore factory settings |
| Home + Power | 2 seconds | Reset the Wi-Fi connection; effect on the local key is not documented |
| Home + OK | 2 seconds | Child lock on/off, **not** a reset |

Power alone for 2 seconds switches a running mower off. No LAN reset is known.

The guide distinguishes Wi-Fi reconfiguration from full factory reset. Use the
vendor flow for a router change and update the manually supplied host if
needed. **Cloud loss prevents new onboarding and replacement-key retrieval; it
does not stop an already-keyed LAN client.**

The mower also has an LTE radio, which the manual says is used where Wi-Fi is
weak or absent and for GPS anti-theft. LAN behavior while it is on cellular is
untested.

The YAML's `protocol_details.ble_observations` records the BLE service UUIDs
and key exchange found by static analysis of the vendor app. They have not been
seen on air, and no BLE client can be built from them yet.

## Persistent local session

Use one persistent TCP connection for status, pushes and queued writes. Do not
open a second connection for actuation.

| Operation | Timing / command |
|-----------|------------------|
| Session negotiation | Once per connection, before status |
| Initial status | DP_QUERY_NEW, decimal 16 (`0x10`), JSON `{}` |
| Refresh raw state | UPDATEDPS, decimal 18 (`0x12`), `{"dpId":[107,108]}` after connect |
| Heartbeat | Every 10 seconds, decimal 9 (`0x09`) |
| Status poll | Every 60 seconds, DP_QUERY_NEW |
| Device pushes | Receive command 8 continuously |
| Writes | Serialize on the session's owner/thread; fail pending writes on disconnect |
| Reconnect | Exponential backoff from 5 to 300 seconds |
| Stale state | After 90 seconds disconnected, mark cached state stale/unavailable |

Reconnect never means idle, docked or successful actuation. Obtain fresh DP
reports before enabling control. DP 107/108 are pushed-only in the retained
implementation; absence from a status reply is not a value and never implies
idle.

### Tuya 3.5 session key

The retained transport uses the generic Tuya 3.5 negotiation before polling:

1. Send command 3 with a fresh random 16-byte client nonce, encrypted under the
   supplied local key.
2. Require command 4 with a 16-byte device nonce and
   `HMAC-SHA256(local_key, client_nonce)` (48 bytes total). Send command 5 with
   `HMAC-SHA256(local_key, device_nonce)`.
3. XOR the two nonces. AES-128-GCM encrypt the XOR value under the supplied
   local key with IV `client_nonce[:12]` and no AAD. The 16-byte ciphertext is
   the session key; discard the tag for this derivation.
4. Use the session key for subsequent `0x6699` data frames and renegotiate on
   every reconnect.

The deterministic dock vector uses the supplied key directly to isolate the
frame codec. It does not prove negotiation or live mower acceptance.

## `0x6699` framing

All integers are big-endian. The 18-byte header is:

| Offset | Size | Field |
|--------|------|-------|
| 0 | 4 | Prefix `00 00 66 99` |
| 4 | 2 | Unknown, zero |
| 6 | 4 | Sequence |
| 10 | 4 | Command |
| 14 | 4 | Length |

The header is followed by a 12-byte IV, ciphertext, a 16-byte AES-GCM tag and
suffix `00 00 99 66`. Use AES-128-GCM with the current session key. AAD is
**header bytes 4 through 17 inclusive** (unknown/sequence/command/length), not
the prefix.

`length = total_frame_bytes - 22`: IV + ciphertext + tag, plus an optional
return code. Thus total size is `18 + length + 4`. Reject wrong prefix/suffix,
incoherent lengths, truncation and every authentication failure before JSON
parsing. Received plaintext can start with a four-byte return code.

CONTROL_NEW is **decimal 13 = `0x0D`**, not `0x13`. Its plaintext begins with
ASCII `3.5` plus twelve zero bytes, followed by compact JSON:

```json
{"protocol":5,"t":1700000000,"data":{"dps":{"1":false}}}
```

Heartbeat, DP_QUERY_NEW and UPDATEDPS omit the fifteen-byte version header.
This is not the older `0x55AA`/CRC or AES-ECB protocol. Writers need a fresh
random 12-byte IV per key/message; only the synthetic vector fixes it.

## Data points

DPS keys are decimal strings. Read-only here means observe the current value;
it does not deny that the vendor may support a write.

| DP | Meaning | Type / range | Access here |
|----|---------|--------------|-------------|
| 1 | Start/task; false also drives home | Boolean | Bounded start/dock only |
| 2 | Pause/resume | Boolean | Bounded pause/resume only |
| 8 | Battery | Integer 0–100 % | Read-only |
| 26 | Volume | Integer 0–100 % | Read-only; write deferred |
| 47 | Child lock | Boolean | Read-only |
| 101 | Rain auto-return | Boolean | Read-only |
| 107 | Mission/activity | Strict Base64 varint message | Pushed only |
| 108 | Charge state/contact | Strict Base64 varint message | Pushed only |
| 109 | Signal | Integer 0–100 % | Read-only |
| 110 | Cutting height | Integer 25–75 mm, step 5 | Read-only; write deferred |
| 118 | **Map-save** progress | Integer 0–100 % | Read-only guard; not mowing progress |
| 125 | Base-station usage | Integer ≥0 minutes | Read-only |
| 126 | Blade usage | Integer ≥0 minutes | Read-only |
| 132 | Smart no-go | Boolean | Read-only; write deferred |
| 134 | Network type | Raw `None` / `Wifi` / `Cellular` strings | Read-only; preserve unknown strings |
| 141 | Sparse lawn | Boolean | Read-only; write deferred |

Preserve raw power-mode and charge-state integers because their numeric enums
are not established.

### Strict DP 107/108 parser

Decode standard Base64 with strict alphabet and padding validation; do not
ignore whitespace or repair bad input. The decoded bytes are a protobuf-like
sequence of unsigned varints:

- `key = (field_number << 3) | wire_type`; only wire type zero is allowed.
- Reject field zero (except the special single-`00` default), every repeated
  field, truncated varints, more than ten bytes, and values above `2^64-1`.
  The tenth byte cannot exceed `0x01`.
- Empty bytes and the single byte `00` both mean no fields and numeric zero
  defaults. Unknown well-formed varint fields may be preserved but not
  interpreted.
- Reject a malformed report rather than replacing valid state with defaults.

DP 107 fields are mission (1), phase (2), state (3), power mode (4), error (5)
and saving-data (6). DP 108 field 1 is raw charge state; field 2 is charger
contact and must be exactly 0 or 1.

Mission values are none 0, recharge 1, whole lawn 2, mapping 3,
mapping-while-mowing 4, temporary 5, remote control 7, scheduled whole lawn 8,
scheduled mapping 9, zone 10, scheduled zone 16, box 17, edge 18 and scheduled
edge 22. The mowing set is 2, 4, 5, 7, 8, 9, 10, 16, 17, 18 and 22. Phases are
none 0, relocating 1, leaving station 3, saving map 5, setting blade height 6
and defogging 9. States are idle 0, running 1, paused 2, aborted 3 and complete
4. Unknown values map to `other` while retaining their raw integer.

Activity derivation is deliberately conservative:

- Error wins over every activity.
- A mowing mission is paused in state 2 and mowing in states 0/1. Completed or
  aborted missions need charger contact to call the mower docked; otherwise the
  result is unknown.
- Recharge is returning away from the charger and docked on contact.
- An empty mission during saving-map/saving-data away from the charger is
  ambiguous, not idle.
- Preserve `explicit_default=true` only when the raw DP 107 bytes are empty or
  exactly `00`. Do not infer it from decoded mission zero: `GAE=` (state only)
  and `CAA=` (explicit mission zero) are not defaults and remain unknown away
  from the charger.
- Only an explicit default plus no charger contact is idle-eligible. Missing DP
  107 with no contact is unknown; contact alone can establish docked. An
  absent/unknown mission never implies idle.
- A valid mowing or recharge DP 107 invalidates stale charger contact to false
  **before** deriving activity. Recharge with an earlier `connected=true` is
  therefore returning, never docked until a later DP 108 proves contact.

### Idle settle and transition rechecks

When the latest candidate is idle but current activity is **mowing or paused**,
retain that activity and start one **15-second** settle timer. Repeated idle
candidates do not extend it. A non-idle result cancels the timer immediately;
an ambiguous result preserves the current activity without restarting it. At
the deadline, recompute from the latest valid mission and contact and publish
idle only if the candidate is still idle. Never fire a blind timer callback.

The retained drive-home sequence includes an explicit default about three
seconds before recharge. The regression sequence is:

```text
DP 107 CAIYAQ== (mowing)
→ EAUYAQ== (saving map)
→ MAE= (saving data)
→ AA== (explicit default; idle pending, still mowing)
→ CAE= (recharge; cancel idle, returning)
→ CAEQARgB (recharge/relocating)
→ DP 108 EAEYAQ== (contact, docked)
```

It must never expose transient idle. Paused is preserved by the same settle
rule. A malformed report changes neither activity, contact nor the pending
timer.

### Synthetic examples

| Input | Result |
|-------|--------|
| DP 107 `CAIYAQ==` | Whole-lawn mission, running, activity mowing |
| DP 108 `CAIQAQ==` | Charge state 2, charger connected |
| DP 107 `EAUYAQ==` | Saving-map phase; away from charger activity remains unknown |

The full dock frame and malformed cases are published in the YAML and checked
by `tests/test_eufy_mower_e15_spec.py`.

## Bounded commands

| Request | DP write | Gate and confirmation |
|---------|----------|-----------------------|
| Start | `{"1":true}` | Advanced/attended; fresh eligible non-paused state; DP 118 not active; subsequent DP 107 mowing |
| Pause | `{"2":true}` | Ordinary, only while mowing; subsequent DP 107 paused |
| Resume | `{"2":false}` | Advanced/attended, paused state, DP 118 not active; subsequent DP 107 mowing |
| Dock | `{"1":false}` | Advanced/attended, DP 118 not active; subsequent recharge/returning and contact reports |

A start request while paused selects **resume, `{"2":false}`**, not DP 1=true.
This routing belongs inside the write guard itself: a direct `start` call while
paused must take the resume path and can never return DP 1=true.
Refuse start/resume/dock whenever `0 < DP 118 < 100`. Start/resume/dock all
require the clear-lawn, direct-observation and physical-STOP gates. All writes
require the owner's control opt-in, a fresh session and subsequent DP
confirmation. Automatic actuation retries are zero.

Optional writes for DP 26, 110, 132 and 141 await a separate safety review.

## References

- [Official E15/E15 Solo/E18 user guide](https://salesforce-knowledge-download.s3.us-west-2.amazonaws.com/000024835/en_US/000024835.pdf)
- [Official app-control support article](https://service.eufy.com/article-description/eufy-E15-E18-Lawn-Mower-How-to-Control-Your-Device-via-the-eufy-App)
- [Community E15 local integration](https://github.com/Thomvanoorschot/ha-eufy-e15)
- [TinyTuya generic 3.5 transport reference](https://github.com/jasonacox/tinytuya)
