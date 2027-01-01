# QuietCool Smart Attic Fan Controller — V1/V2 BLE

> **Status**: Spec Available — identify-only, untested on project hardware
> **Protocol**: BLE GATT, UTF-8 JSON with V1 long keys or V2 compact keys
> **Manufacturer**: QuietCool (active)
> **Companion app**: QuietCool Smart Control (`com.quietcool.smartcontrol`)

## Overview

This page covers the bounded local BLE profile for the QuietCool Smart Attic
Fan Control hub, including IT-AF-SMT and the AFG SMT and AFR SMT packages. It
supports protocol transcription for login/pairing, identity and state reads, timer and
TH operation, complete threshold writes, and Idle stop. It does not document a
cloud API or fan installation procedure.

The machine-readable source of truth is
`device-specs/devices/quietcool-smart-attic-fan.yaml`. Consumer integration is
`identify_only`: a dedicated handler still needs to implement fragmented and
coalesced JSON, per-connection login/dialect detection, request correlation,
FanType gating, and attended write gates. The spec has no generic entities,
executable command payloads, or `protocol_handler` declaration. Commands below
are documentary operations for that handler, not generic one-tap GATT writes.

| Model | Speeds | Firmware and dialect |
|-------|--------|----------------------|
| AFG SMT PRO-2.0 | Two | Reported V3.0, V1 dialect |
| AFG SMT ES-3.0 | Three | Reported V4.1, V2 dialect |
| AFG SMT PRO-3.0 | Two | Not known |
| AFR SMT PRO-1.3 | Two | Not known |
| AFR SMT PRO-2.0 | Two | Not known |
| AFR SMT ES-2.0 (two generations in the app) | Three | Not known |

The model name never decides the dialect or unlocks `MEDIUM`; the login reply
and the live `FanType` do.

### Evidence boundaries

- **This project:** no controller or fan was scanned, connected, paired, reset,
  updated, or driven. No raw owner packet capture or real identifier is held.
  Overall testing status is `untested`; individual protocol facts are
  `reported`.
- **Public implementation:** the pinned MIT-licensed
  [`rwarner/ha-quietcool-ble`](https://github.com/rwarner/ha-quietcool-ble/tree/5a6ef09822c854f4c86c8a795cabbe75d48dab86)
  integration and its offline discovery/timer tests supplied the wire details.
  Its reports of working V3.0 and V4.1 hardware are third-party evidence, not
  verification by this project.
- **Vendor documents:** the model-specific IT-AF-SMT owner guide supplied
  pairing, indicator, timer, and humidity behavior. The IT-AF-SMT
  specification sheet supplied the 20–140 °F setting range and prints FCC
  number 2APQIIT-AF-SMT. The AFG SMT and AFR SMT guides supplied the other model
  names. None is a BLE byte-level reference.
- **Synthetic vectors:** the independent tests use invented values only. No
  real UDID, PhoneID, node ID, session code, serial, or address appears here.

## Discovery

Exactly two advertisement alternatives select this spec:

1. A case-sensitive local name beginning with `ATTICFAN`.
2. Company ID `0x6133` (decimal 24883) **and** a manufacturer payload beginning
   with ASCII `tticfan` (hex `7474696366616e`). Trailing bytes are allowed.

The payload prefix starts after the two company bytes. On the air, the complete
manufacturer value begins `33 61` followed by `tticfan`, which explains the
`3atticfan` description in public research. A host normally exposes company
`0x6133` separately and `tticfan...` as the payload.

The shared GATT UUIDs are **never a basis for selection**. Their presence does
not, however, disqualify an independent valid matcher: `ATTICFAN` together with
both shared UUIDs is a positive vector and still matches.

These do **not** select QuietCool:

- `000000ff-0000-1000-8000-00805f9b34fb` alone or together with
  `0000ff01-0000-1000-8000-00805f9b34fb`, without an independent valid matcher;
- `0000ff01-0000-1000-8000-00805f9b34fb` alone;
- company `0x6133` with a missing, empty, short, or different payload;
- `tticfan` under another company ID;
- an `ATTICFAN` substring anywhere other than local-name offset zero.

The shared service is also used by LOOI and Spider Farmer products. Their
shared-UUID advertisements are explicit negative test vectors and must never
select QuietCool. Discovery performs no writes.

## Initial Setup

No router provisioning or cloud account is required for this direct BLE path.
A new client does need an application-level PhoneID registered with the
controller. This is separate from OS Bluetooth pairing and bonding.

| Property | Value |
|----------|-------|
| Setup required | Yes for a client without a registered PhoneID |
| Existing-credential route | Reuse a privately preserved PhoneID and log in |
| New-client route | Enter application pairing mode and register a new random PhoneID |
| Wi-Fi credentials | Not applicable to this profile |
| Confidence | Medium — vendor guide and working public integration, not replayed here |

For a new identifier, generate a cryptographically random 8–100 character ASCII
alphanumeric/hyphen string and store it privately. The public integration uses
16 lowercase hexadecimal characters for newly generated IDs; other lengths and
UUID-shaped identifiers are reported accepted. Never use the synthetic
`TESTPHONE-0001` example as a real credential.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes — application PhoneID authorization, not an OS bond |
| Security mode | `app_layer` |
| Bonding | `none` reported for the direct BLE connection |
| PIN | None established |
| One central at a time | Unknown; close competing clients if busy |
| One bond at a time | No; multiple application PhoneIDs are reported |
| Confidence | Medium; not replayed by this project |

To pair the first client, hold the powered hub's **Pair** button until the
Bluetooth indicator begins to blink. The IT-AF-SMT guide gives no numeric hold
duration, so none is invented. Once one client is authorized, its **Enter Pair
Mode** function can open pairing for another client without physical access.
The flashing indicator is only a pairing signal; **all LED/light control is
excluded** and no light opcode or entity exists.

Both dialects accept the same long-form Login body:

```json
{"Api":"Login","PhoneID":"TESTPHONE-0001"}
```

Detect the wire dialect from the response, not from the request or model name:

- V2 when numeric `A=13`, or `R` is present, or `P` is present; otherwise V1.
- `Result`, falling back to compact `R`, must be exactly `Success`.
- `PairState`/`P` with a non-success result means unauthenticated. An
  incomplete or unexpected response also fails closed, never as success.

A V1 success example is `{"Result":"Success","PairState":"No"}`. A V2 success
may arrive as `QQ{"A":13,"R":"Success","P":"No"}`. Strip the transport `QQ`
before JSON parsing; it is not part of the JSON document.

A new client must not select a Pair dialect before verification. Follow the
pinned try-and-verify sequence:

1. Send V1 `{"Api":"Pair","PhoneID":"TESTPHONE-0001"}`, then reconnect and send
   the common Login with the same new ID. Fresh `Success` completes enrollment
   as V1 and suppresses every V2 Pair write. `Beyond` is terminal. Any other V1
   result permits the V2 attempt.
2. Only after V1 fails that fresh-login verification, send V2 PairMode
   `{"A":15}`, then `{"A":14,"P":"TESTPHONE-0001"}`.
3. Reconnect again and require Login `Success` with the same new ID before
   treating V2 enrollment as persistent. Otherwise fail closed with no further
   Pair or control writes.

A Pair acknowledgement alone never proves persistence. Some V2 firmware is
reported to time out or drop the connection, which is why each fresh Login is
the actual verdict. `Beyond` reports that the 50-ID table is full; this spec
offers no reset-based recovery. No operation for removing one ID is established.

## Factory Reset and Rejoin

**Factory reset is unknown and excluded.** Do not issue a reset API, infer reset
from power cycling or pairing, or experiment on a mains-powered controller. A
full PhoneID table is not permission to reset it.

**Rejoin needs no router change or reset.** A replacement client with the same
privately preserved PhoneID reconnects and logs in again. Without that ID, use
physical or app-assisted pairing and verify the new ID on a fresh connection.
No persistent session code is reused.

## GATT and JSON Stream

| UUID | Role | Properties |
|------|------|------------|
| `000000ff-0000-1000-8000-00805f9b34fb` | Shared JSON service | — |
| `0000ff01-0000-1000-8000-00805f9b34fb` | Requests and responses on one endpoint | Write with response, notify |

Subscribe before the first write. Serialize one complete request and its
response wait at a time. Encode requests as UTF-8 JSON, split only at the actual
connected write limit, and write chunks in order with response. Notification
boundaries have no message meaning.

A receiver must:

1. Append notification bytes in arrival order, with a 1024-byte buffer bound
   and a 10-second response deadline.
2. At each new logical message, remove JSON whitespace and then strip exactly
   one leading `QQ`. A lone `Q` waits for another byte; `QQ` inside a JSON
   string remains data.
3. Preserve an explicit **QQ-consumed, awaiting-object** state when a chunk ends
   after the prefix. Only `{` may continue it; another `Q` is not a new prefix.
   Bare `QQ`, `QQQQ{}`, and trailing `{"A":1}QQ` are malformed regardless of
   where notifications split those bytes.
4. Require `{`, decode UTF-8, and use incremental JSON raw decoding. Whole-
   buffer `json.loads` cannot handle coalesced objects with trailing data.
5. Emit only JSON objects and resume prefix handling on the remainder. This
   covers arbitrary fragmentation, coalesced V1/V2 objects, and a `QQ` prefix
   split across notifications.
6. Buffer incomplete JSON or split UTF-8. Reject invalid leading data,
   non-object JSON, malformed final input, invalid UTF-8, overflow, and either a
   nonempty remainder **or awaiting-object state** at the deadline. Never turn
   a partial object into a default response.

The strict coalescing and final-error behavior is the future handler's
fail-closed contract. Synthetic tests cover every byte boundary, every two-chunk
split of the malformed prefix cases, and coalesced objects; no claim is made
that every layout was observed on real hardware.

## Dialects and Work State

V1 is reported before firmware 3.9 and uses long operation/field names. V2 is
reported at 3.9 and later, uses numeric `A` request codes and compact response
keys, and may prepend `QQ`. These are wire dialect labels, not marketing
version numbers.

| Operation | V1 request | V2 request |
|-----------|------------|------------|
| Fan info | `{"Api":"GetFanInfo"}` | `{"A":17}` |
| Work state | `{"Api":"GetWorkState"}` | `{"A":1}` |
| Parameters | `{"Api":"GetParameter"}` | `{"A":2}` |
| Version | `{"Api":"GetVersion"}` | `{"A":3}` |
| Remaining time | `{"Api":"GetRemainTime"}` | `{"A":8}` |

`N` in fan info indicates V2; `Name` indicates V1. Work-state keys normalize as
follows:

| Meaning | V1 key | V2 key (`A=1`) | Decoding |
|---------|--------|----------------|----------|
| Temperature | `Temp_Sample` | `T` | Finite number/numeric string, raw 0–2000; `raw / 10` °F |
| Humidity | `Humidity_Sample` | `H` | Finite number/numeric string, raw 0–100; already percent |
| Mode | `Mode` | `M` | Required exact `Idle`, `Timer`, or `TH` |
| Range | `Range` | `R` | Optional exact `LOW`, `MEDIUM`, or `HIGH` |
| Sensor state | `SensorState` | `S` | Optional exact `Normal` or `Error` |

Both synthetic V1 and V2 vectors contain temperature raw `908`, humidity `23`,
mode `TH`, and range `HIGH`: the result is **90.8 °F**, **23%**, **TH/HIGH**.
Humidity is not divided by ten. Missing, nonnumeric, nonfinite, or out-of-range
measurements become `null`, never zero. Missing `Mode` is rejected, as is an
unknown value in a present `Mode`, `Range`, or `SensorState`; an unknown mode
must never silently become `Idle`. Absent `Range` or `SensorState` yields
`null`; explicit JSON `null` on either present field is invalid and rejects in
both dialects, including V2 aliases `R` and `S`.

The version and remaining-time replies have their own maps:

| Operation | V1 key | V2 key | Meaning |
|-----------|--------|--------|---------|
| Version | `Version` | `V` | Firmware version string |
| Version | `ProtectTemp` | `P` | Over-temperature cutoff; the public integration reads it as °F, unconfirmed |
| Version | `Create_Mode` | `M` | Create mode string |
| Version | `MCU_Version` | `H` | MCU version string |
| Version | `HW_Version` | — | Hardware version string, from the public integration only |
| Version | `Create_Date` | `D` | Create date string |
| Remaining time | `RemainHour` | `H` | Hours |
| Remaining time | `RemainMinute` | `M` | Minutes |
| Remaining time | `RemainSecond` | `S` | Seconds |

Remaining time is a live countdown only in `Timer` mode. In `TH` and `Idle` the
controller is reported to return the last stored duration instead.

## Parameters, FanType, and Humidity

Compact keys are operation-scoped. In particular, `H` is humidity sample in
`A=1`, humidity trigger in `A=2`, and hours in `A=7`. It is not a global field.

| Long parameter | V2 `A=2` key | V2 write key | Meaning |
|----------------|--------------|--------------|---------|
| `GetTemp_H` | `D` | `B` in `A=6` | High temperature threshold, °F |
| `GetTemp_M` | `E` | `C` in `A=6` | Middle temperature threshold, °F |
| `GetTemp_L` | `F` | `D` in `A=6` | Low temperature threshold, °F |
| `GetHum_H` | `G` | `E` in `A=6` | Humidity **cutout** |
| `GetHum_L` | `H` | `F` in `A=6` | Humidity **trigger**; 255 disables |
| `GetHum_Range` | `I` | `G` in `A=6` | Humidity-run speed |
| `FanType` | `C` | — | Live speed capability gate |
| `GetHour` | `J` | `H` in `A=7` | Timer hours |
| `GetMinute` | `K` | `M` in `A=7` | Timer minutes |
| `GetTime_Range` | `L` | `R` in `A=7` | Timer speed |
| `GuideSetup` | `M` | — | Guide-setup state; read only, writes are excluded |

Only exact `FanType: THREE` enables `MEDIUM`. `TWO`, a missing value,
lowercase, garbage, or an unknown value offers only `LOW` and `HIGH`. Apply the
same gate to timer speed and humidity-run speed. Observing `Range: MEDIUM`
does not unlock writes.

Humidity has two different thresholds, and cutout is checked first:

1. At or above `GetHum_H` (V2 `G`), stop or inhibit the fan regardless of
   temperature or trigger. This is the long-key **H=cutout** semantic.
2. Otherwise, after temperature has not triggered, humidity strictly above
   `GetHum_L` (V2 `H`) runs the fan at `GetHum_Range`. This is **L=trigger**.
   Value `255` disables the humidity trigger, not the cutout.

Thus a 90% cutout wins at sample 90 even with a 70 trigger; sample 71 triggers,
70 does not. These comparisons and the cutout-before-trigger case have
independent vectors.

## Timer, TH, Thresholds, and Idle

**Saving a timer does not start the fan.** With example values 6 hours,
30 minutes, HIGH:

| Operation | V1 | V2 |
|-----------|----|----|
| Save only | `{"Api":"SetTime","SetHour":6,"SetMinute":30,"SetTime_Range":"HIGH"}` | `{"A":7,"H":6,"M":30,"R":"HIGH"}` |
| Start, second write | `{"Api":"SetMode","Mode":"Timer"}` | `{"A":9,"M":"Timer"}` |

A start sends the selected `SetTime` and waits up to 10 seconds for an exact,
correlated success response:

- V1: `Result=Success` on the sole in-flight SetTime request; a present `Api`
  must also be `SetTime`, while its absence is the pinned V1 response shape;
- V2: `A=7` and `F=TRUE`.

Only that response permits the `SetMode Timer` write. Failure, malformed,
wrong-operation, and timeout outcomes emit no Timer activation and surface an
error. Saving sends no `SetMode`. Hours are 0–23 and minutes 0–59 in the public
client; actual cross-firmware acceptance still needs hardware checks. Validate
FanType before any `MEDIUM` write.

**TH activation** is `SetMode Mode=TH` in V1 or `{"A":9,"M":"TH"}` in V2.
Read and verify current thresholds first: TH can run the fan automatically now
or later.

**Threshold writes must be complete.** Read the current parameter block, then
send all three temperatures, cutout, trigger, and humidity speed. Partial writes
are reported ignored and are forbidden. The synthetic complete-write vectors
are:

```json
{"Api":"SetTempHumidity","SetTemp_H":90,"SetTemp_M":80,"SetTemp_L":70,"SetHum_H":90,"SetHum_L":70,"SetHum_Range":"HIGH"}
```

```json
{"A":6,"B":90,"C":80,"D":70,"E":90,"F":70,"G":"HIGH"}
```

Temperature fields use the vendor-documented 20–140 °F setting range. Cutout is
0–100%; trigger accepts exactly 0–100% or sentinel 255, rejecting 101–254.
Read back after writing.

Timer start, TH activation, and threshold writes can energize a mains-powered fan or change later automatic behavior and
need current-state readback.

**Idle is the stop:**

| V1 | V2 |
|----|----|
| `{"Api":"SetMode","Mode":"Idle"}` | `{"A":9,"M":"Idle"}` |

Keep Idle available whatever else is gated. Do not substitute
an unvalidated direct-speed operation for stop.

## Firmware catalog

The public [version catalog](https://myquietcool.com/update/firmware/test/QM.json)
now supplies images for versions 2.1, 4.1, 4.3, 4.4 and 4.5; the two 4.4
entries have identical bytes. 4.4 is the production entry, which the vendor app
offers by default; 4.5 is the "qc" entry. The 4.5 image has SHA-256
`edf3251c49db5cd6c89d8727ebce65bda66702b3f0b0d23bf19c5dbb1fa8b94a`.
These are preserved public artifacts and hashes, not a model-compatibility,
signing, installation or recovery claim. All are ESP-IDF application images for
the ESP32 with an appended SHA-256 digest and no appended signature block. What
a given board enforces is unknown.

The fan downloads its own update over Wi-Fi. Static analysis of the vendor app
and the owner guide give this order; this project has not run it:

1. The app reads the fan's version and compares it with the catalog.
2. It sends an Upgrade message carrying an image URL.
3. After the fan replies, it sends the home Wi-Fi name and password over BLE.
4. The fan joins Wi-Fi and downloads the image over HTTP, while the app polls
   the update state about every 4 seconds.
5. The guide says the hub reboots when the download succeeds.

The only version comparison seen is in the app. Whether the fan checks the URL,
refuses a downgrade, or verifies a signature is unknown.

## Explicit Exclusions

This bounded profile excludes router discovery/provisioning and Wi-Fi
credentials, every reset API, firmware update/upgrade/OTA commands, unvalidated
direct `SET_SPEED` (`A=18`), all LED/light control, preset/guide/fan-info
writes, and every operation not listed above. No light entity or light opcode
exists. Preserving the public firmware catalog adds no executable update
surface.

## Verification

`tests/test_quietcool_smart_attic_fan_spec.py` uses only the Python standard
library for protocol operations. It independently transcribes the spec's
matcher, incremental JSON codec, login/work-state normalizers, parameter maps,
FanType gate, humidity rules, and command sequences. It covers:

- ATTICFAN and company-plus-payload positives, plus LOOI, Spider Farmer,
  service-only, characteristic-only, wrong-company, and wrong-payload negatives;
- arbitrary fragmentation, coalescing, split `QQ`, split UTF-8, malformed JSON,
  overflow, invalid measurements, and invalid states;
- V1/V2 90.8 °F and 23% work state, compact-key scoping, cutout/trigger order,
  and exact `THREE` gating;
- timer-save versus gated timer-start, complete thresholds, start/stop
  classifications, and the absence of executable or light surfaces.

These are offline consistency checks, not hardware verification.

## References

- [QuietCool IT-AF-SMT Smart Attic Fan Control owner's guide (PDF)](https://quietcoolsystems.com/wp-content/uploads/2024/08/IT-AF-SMT-Owners-Guide-6-30-23-Web.pdf) —
  model-specific vendor guide for pairing, Bluetooth indicator, timer, smart
  mode, and humidity behavior. Verified as `application/pdf` on December 2,
  2026.
- [QuietCool IT-AF-SMT specification sheet (PDF)](https://quietcoolsystems.com/wp-content/uploads/2024/01/IT-AF-SMT-R1.pdf) —
  model specifications and 20–140 °F setting range.
- [`rwarner/ha-quietcool-ble` at `5a6ef098`](https://github.com/rwarner/ha-quietcool-ble/tree/5a6ef09822c854f4c86c8a795cabbe75d48dab86) —
  pinned public protocol implementation and offline tests.
