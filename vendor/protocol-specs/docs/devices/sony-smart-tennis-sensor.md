# Sony Smart Tennis Sensor SSE-TN1W — Bluetooth Classic ATCAP

> **Status**: Spec Available (untested; identify-only consumer integration)
> **Protocol**: Bluetooth Classic BR/EDR RFCOMM, Identify and ATCAP 0.22
> **Manufacturer**: Sony
> **Manufacturer Status**: Product unsupported; companion/backend lifecycle ended

## Overview

The SSE-TN1W is a racket-mounted tennis sensor with Live and Memory modes. Its
Android companion speaks a vendor RFCOMM protocol, **not BLE GATT and not generic
SPP**. The official SDK supplies a Host-app API and setup instructions, but does
not document the sensor's wire protocol or include the required Host app.

This page and the machine spec are deliberately bounded to:

- Identify compatibility negotiation and RTC connect;
- read-only version, information, sensor-status, and sync-count queries
  (`80`–`83`);
- the empty, non-destructive live-stop command (`93`);
- raw vibration/motion sample framing and normalized full-scale decoding;
- sensor notifications (`60`) and their empty reply (`e0`);
- the layout, without interpretation, of the impact-feature block (`61`).

There is no live-start/configuration command, derived shot metric, Memory
import, `96` delete, `f2` firmware path, or generic entity. The live-start and
Memory transfer layouts are documented below for reference only. Swing type, impact
position, speeds, spin, energy, and probabilities are phone-side analysis
outputs, not fixed fields in a sensor shot packet. Raw channel axes and physical
units are not known.

All byte layouts are **reported from static analysis**, not confirmed against
hardware. No sensor, live traffic, account, real UDID, capture, or real shot
history was used.

## Hardware and documentation

| Property | Value |
|----------|-------|
| Covered model | Sony Smart Tennis Sensor SSE-TN1W |
| Inquiry name | `SSE-TN1` prefix; the guide shows `SSE-TN1 XXXX` with a unit suffix |
| Control transport | Bluetooth Classic BR/EDR RFCOMM |
| SDP control service | `188607e4-ae98-4db6-8cce-6624c3015ddd` (`ARIAKE`) |
| Socket API choice | Insecure RFCOMM in the Android companion |
| Generic SPP fallback | None; do not substitute the SPP UUID |
| CoreBluetooth | Cannot open this RFCOMM control path |
| Owner manual | [Sony SSE-TN1W Help Guide, 4-535-938-11(3)](https://helpguide.sony.net/sports/tn1/v1/en/cover/level1_04.html) |
| SDK guide | [Official SSE-TN1W SDK Developer's Guide 1.0](https://github.com/sony/smarttennissensorsdk/blob/be780ab2d726370b734878fd71ebaa3f9fa5cbbf/SmartTennisSensor_SDK_Developers_Guide.pdf) |

The owner guide resolved when checked on 2026-12-02. It documents physical
controls and modes, not ATCAP bytes.

## Initial setup, pairing, and rebinding

The official SDK guide requires pairing in the host's Bluetooth settings before
use:

1. Turn the sensor on with an approximately one-second power-button hold.
2. Hold the power button for about seven seconds, continuing through the
   initial indication until the blue light blinks slowly.
3. Run a Classic inquiry. Select a result only when its name starts `SSE-TN1`
   **and** its SDP data contains
   `188607e4-ae98-4db6-8cce-6624c3015ddd`. For a known unit, compare the name's
   final four digits with the hardware privately; never publish the suffix.
4. Complete pairing in the host Bluetooth settings. The guide does not
   establish a PIN or a particular SSP authentication model for this spec.
5. After power-on, hold the sensor's Bluetooth button for two to three seconds
   to select Bluetooth mode. The blue light blinks intermittently.
6. Open RFCOMM to the ARIAKE UUID and complete Identify before issuing queries.
   The stock app also listens for an incoming insecure RFCOMM connection under
   the name `ARIAKE` and the same UUID, and uses whichever direction connects
   first. Whether a sensor actually dials the host is untested.

The Android app's insecure socket constructor and the guide's pairing
requirement describe different layers. The constructor does not prove that
every host/controller leaves the link unencrypted, and it does not erase the
pairing requirement. Actual SSP/bond behavior remains untested.

Only one companion/SDK client can use the sensor at a time according to the
official guide. Close another client before connecting. If connection does not
succeed within about five minutes, the owner guide says the sensor returns to
Memory Mode.

**Factory reset:** unknown. The retained official guides and bounded protocol
audit establish no factory-reset command or physical reset procedure. A power
cycle, host-side unpair, live stop, or Memory import is not a factory reset.
Effects on pairing and stored records must not be guessed. Notification ID 34
reports that the sensor was reset to factory settings, but no trigger is known.

**Rebinding:** close the old host, repeat the pairing-mode hold, and pair the
replacement host. Remove only the old host's stale Bluetooth entry if needed;
no factory reset is required. No sensor-side selective unpair command is known.

## Discovery and session lifecycle

Do not match a generic Sony name, Sony OUI, or SPP record. The two discovery
conditions are conjunctive:

```text
inquiry name starts "SSE-TN1"
AND SDP contains 188607e4-ae98-4db6-8cce-6624c3015ddd
```

The RFCOMM stream then uses this order:

1. Client sends Identify command `2`.
2. Sensor sends Identify command `0`.
3. Client validates the version fields and answers Identify command `1`.
4. Client sends `90` with the current local wall-time RTC and waits for `10`.
5. Client sends empty `80`, waits for `00`, then empty `81`, and waits for `01`.
6. Empty `82` and `83` are read-only status/count queries. The stock app sends
   `82` then `83` once RTC connect succeeds and every 60 seconds while connected.
   One in-flight command is a conservative replacement-client policy.
7. An attended shutdown may send empty `93` and wait for empty `13`. This stops
   live sensing without importing or deleting records. This spec intentionally
   supplies no corresponding start.

Identify is a compatibility check, **not authentication**. It contains no
nonce, password, signature, challenge, key exchange, or application-layer
cipher. Do not continue to RTC connect after a version failure.

### Identify grammar

Identify is a fixed, unescaped 20-byte frame:

| Decoded offset | Size | Meaning |
|---:|---:|---|
| 0–2 | 3 | `ff ff fd` |
| 3 | 1 | Identify major `00` |
| 4 | 1 | Identify minor `01` |
| 5 | 1 | Command `0`, `1`, or `2` |
| 6–15 | 10 | Command data/reserved |
| 16 | 1 | Zero in app-built frames; not checked by the recovered receiver |
| 17–19 | 3 | `ff ff fe` |

A compatible sensor command `0` has Identify major `0`, Identify minor at most
`1`, data byte 0 equal to `0` (ATCAP major), and data byte 1 below `0x17`
(ATCAP minor below 23). The client ACK uses result `0` in data byte 0 on success
or `2` on failure. The ACK answers the sensor's command `0`, not the client's
command `2`. Normal ATCAP continues to emit version `0.22`.

Synthetic examples:

```text
client command 2:  ff ff fd 00 01 02 00 00 00 00 00 00 00 00 00 00 00 ff ff fe
client ACK 1 OK:   ff ff fd 00 01 01 00 00 00 00 00 00 00 00 00 00 00 ff ff fe
sensor command 0:  ff ff fd 00 01 00 00 16 00 00 00 00 00 00 00 00 00 ff ff fe
```

A receiver should match the sensor's Identify on `ff ff fd 00` only (header and
Identify major `0`). Then it checks the Identify minor at offset 4 (`0` or `1`)
and the command at offset 5 (`0`). The `01` in these examples is the minor that
app-built frames use, not a fixed byte.

## ATCAP framing and escaping

Normal decoded ATCAP frames are:

| Decoded offset | Size | Meaning |
|---:|---:|---|
| 0–2 | 3 | `ff ff ff` |
| 3 | 1 | Major `00` |
| 4 | 1 | Minor `16` (22) |
| 5 | 1 | Opcode |
| 6 | 1 | **Unescaped** payload length `N`, 0–255 |
| 7 | `N` | Payload |
| `7+N` | 1 | Required `00` reserved byte; not a checksum |
| `8+N`–`10+N` | 3 | `ff ff fe` |

Decoded size is `11+N`. Encoded size is `11+N+E`, where `E` is the number of
inserted payload escapes. The length field therefore cannot be used as an
on-wire byte count before unescaping.

To encode, copy the seven-byte header. Append each payload byte; after appending
`ff`, if the immediately preceding **encoded payload** byte is also `ff`, append
`00`. Append the reserved zero and trailer unchanged. Header, reserved byte, and
trailer are never escaped.

To decode, remove `00` only in the exact encoded `ff ff 00` context, preserving
the native receiver's first-two-payload-position behavior. An original zero
following an escape is distinct and must be retained. Require the decoded
length, reserved zero, and trailer after unescaping.

```text
decoded: ff ff ff 00 16 aa 07 ff ff 01 ff ff 00 ff 00 ff ff fe
on-wire: ff ff ff 00 16 aa 07 ff ff 00 01 ff ff 00 00 ff 00 ff ff fe
```

Opcode `aa` is made up for this framing example. Inserted zeros are at wire
offsets 9 and 13; the original payload zero is at offset 14; the reserved zero
is at offset 16.

**Known defect:** when `N=255` and the first payload byte is `ff`, the stock
sender uses the `ff` length byte as look-behind and inserts a zero. The stock
receiver pre-copies the first two payload positions and produces 256 decoded
payload bytes. Reject this combination for new clients; do not silently repair
it or assume it round-trips. Other 255-byte payloads remain supported.

RFCOMM reads have no message boundaries. Keep a persistent buffer across split
and coalesced reads. Identify consumes exactly 20 bytes. For ATCAP, locate the
unescaped trailer within the 394-byte absolute bound, unescape, and validate.
All command/response offsets in the machine spec count **decoded** bytes.

## RTC connect

RTC is eight bytes:

| Payload offset | Type | Meaning |
|---:|---|---|
| 0 | `u8` | Years since 2000 |
| 1 | `u8` | Month 1–12 |
| 2 | `u8` | Day 1–31 |
| 3 | `u8` | Hour 0–23 |
| 4 | `u8` | Minute 0–59 |
| 5 | `u8` | Second 0–59 |
| 6–7 | `u16be` | Milliseconds 0–999 |

The Android client adds the current default-timezone offset to epoch
milliseconds before native calendar serialization, yielding local wall-time
fields. This is the recovered mechanism, not proof of every stored timestamp's
intended timezone. Validate real calendar dates and apply payload escaping after
building the decoded `90` frame.

```text
90 example: ff ff ff 00 16 90 08 14 01 02 03 04 05 00 06 00 ff ff fe
RTC:        2020-01-02 03:04:05.006 (synthetic)
```

The `10` response is `status:u8` followed by an unlabelled `u32be`. Only status
is consumed by the stock connect callback; do not invent a meaning for the
second field.

## Read-only queries and status decoding

All four requests have empty payloads:

```text
80: ff ff ff 00 16 80 00 00 ff ff fe
81: ff ff ff 00 16 81 00 00 ff ff fe
82: ff ff ff 00 16 82 00 00 ff ff fe
83: ff ff ff 00 16 83 00 00 ff ff fe
```

| Request | Response / payload length | Decoded payload |
|---|---|---|
| `80` | `00`, 35 bytes | model 16 bytes, firmware-version bytes 3, region 16 bytes |
| `81` | `01`, 20 bytes | private UDID 16 bytes, `storage_size:u32be` |
| `82` | `02`, 19 bytes | status layout below |
| `83` | `03`, 3 bytes | `status:u8`, `total_count:u16be` records |

Model, region, firmware, and UDID fields remain fixed-width bytes; text encoding
and padding were not established. A real UDID must never be committed or logged
into public examples. The storage-size unit and the `03.status` value meanings
are unknown. `83` is only a count query: it does not import or erase records.

### `02` sensor status

Offsets below are payload-relative; add 7 for decoded-frame offsets.

| Payload offset | Type | Meaning and unit boundary |
|---:|---|---|
| 0 | `u8` | Raw battery byte; percent is `floor(raw * 100 / 255)` with integer arithmetic |
| 1 | `u8` | Charge code: 0 discharging, 1 charging, 2 fully charged (from the app's diagnostic text); the app treats other values as 0 |
| 2–5 | `u32be` | Temperature-named raw value; unit, signedness, and scale are not established |
| 6–13 | RTC[8] | Same calendar layout as `90`; milliseconds are `u16be` |
| 14 | `i8` | Signed storage value; the app shows `storage * 100 / storage_size` as a "Memory" percentage. Unit, and used versus free, unknown |
| 15–18 | `f32be` | IEEE-754 voltage-named float, passed directly with no integer scale; engineering unit unstated |

The memory percentage uses integer arithmetic and is 0 when `storage_size` (from
`01`) is 0. Do not divide battery by 256, round instead of truncating, label
temperature as C/F, call storage used or free, or silently declare volts. The machine spec
uses `temperature_raw`, `storage_raw`, and `voltage_raw` to preserve those
boundaries.

Synthetic `02` response:

```text
ff ff ff 00 16 02 13 cc 01 00 00 00 1a 14 01 02 03 04 05 00 06 fb 40 70 00 00 00 ff ff fe
```

It decodes to battery raw 204 / 80%, charge raw 1 (charging), temperature raw 26, RTC
2020-01-02 03:04:05.006, storage raw −5, and voltage raw float 3.75. The last
three numeric values are synthetic codec fixtures, not physical-unit claims.

Synthetic `03` response:

```text
ff ff ff 00 16 03 03 00 12 34 00 ff ff fe
```

This is status 0 and total count `0x1234 = 4660` records, with no side effects.

## Sensor notifications (`60`) and the `e0` reply

The sensor can send opcode `60` with a one-byte notification ID at decoded
offset 7. The labels follow what the Android app does or shows for each ID:

| ID | Meaning |
|---:|---|
| 1 | Bluetooth turned off; sensor in Memory Mode |
| 2 | Powered off |
| 3 | Automatic power-off after an error |
| 16 | Battery low |
| 17 | Sensor memory low |
| 18 / 19 / 20 | Charge state becomes 1 / 0 / 2 |
| 34 | Sensor was reset to factory settings |
| 128 | Battery protection, abnormal battery temperature |
| 130 | Battery empty |
| 131 | Sensor memory full |
| 32, 48, 144, 145, 146 | Used by the firmware-update screen; exact meaning unknown |
| 33, 129 | Recognized; meaning unknown |

The stock app answers every accepted `60` with an empty `e0`. The effect of
omitting that reply is untested.

```text
e0: ff ff ff 00 16 e0 00 00 ff ff fe
```

## Impact-feature block (`61`)

This optional block has `N=73`: a block type at decoded offset 7 that must be 1,
twelve `u16be` values at offsets 8–31, and twelve `f32be` values at offsets
32–79. The app attaches them to the next detected impact and also works without
them. Their names and units are unknown.

## Other incoming opcodes

A receiver should accept these by length and ignore them:

| Opcode | `N` | Meaning |
|---|---|---|
| `11`, `71` | 1 | Unknown; the stock app drops them |
| `70` | 2 | Unknown; the stock app drops it |
| `72` | 3 | Response of the excluded firmware path |
| `12`, `20`, `21` | 1 | Live-start status responses |
| `14`, `16`, `5f` | 1 | Memory start, delete, and completion status |
| `15` | 0 | Memory stop response |
| `50` | `4+15k`, k 0–16 | Memory record descriptor |
| `51` | at least 2 | Memory data chunk |

## Raw live sample framing

Opcodes `30/40` carry vibration samples and `31/41` carry motion samples. All
use this decoded prefix:

| Decoded offset | Type | Meaning |
|---:|---|---|
| 7–14 | RTC[8] | Base timestamp |
| 15–17 | `u24be` | Sequence, modulo 2^24 |
| 18 | `u8` | `T`, number of time samples |
| 19 | `u8` | Channel-enable mask |
| 20–21 | `u16be` | Sampling rate in Hz |
| 22 | `u8` | Encoding 0, 1, or 2 |
| 23… | bytes | Encoded sample data |

Samples are time-major. Normalized values are dimensionless full-scale ratios,
not proven `g`, `m/s²`, `degrees/s`, or another engineering unit. No axis names
or shot fields are assigned.

### Vibration (`30/40`)

Let `C=popcount(mask)`. There are `C` scalars per time sample.

| Encoding | Wire scalars | Normalization |
|---|---|---|
| 0 | `C*T` unsigned 8-bit values | `(x−128)/128` |
| 1 | Packed unsigned 12-bit pairs; complete pairs required | `(x−2048)/2048` |
| 2 | `C*T` unsigned big-endian 16-bit values | `(x−32768)/32768` |

For encoding 1, each three-byte group decodes as:

```text
s0 = (b0 << 4) | (b1 >> 4)
s1 = b2 | ((b1 & 0x0f) << 8)
```

Retained synthetic vector:

```text
ff ff ff 00 16 30 13 14 01 02 03 04 05 00 06 00 00 02 02 01 08 00 01 ab cd ef 00 ff ff fe
```

It has sequence 2, `T=2`, mask 1, rate 2048 Hz, encoding 1, and packed bytes
`ab cd ef`. The raw scalars are 2748 and 3567; normalized values are
0.341796875 and 0.74169921875. Sequence 2 is valid only mid-stream when the
next expected sequence is 2, not as the first frame after reset.

### Motion (`31/41`)

Define `R=popcount(mask & 0xf7)` and `A=(mask>>3)&1`. Each non-bit-3 group
produces three regular scalars per time sample; bit 3 produces four auxiliary
scalars. Thus `S=3R+4A`. Regular values precede auxiliary values within each
time sample.

| Encoding | Wire order per time sample | Normalization |
|---|---|---|
| 0 | `3R` signed 8-bit regular, then `4A` signed 8-bit auxiliary | Regular `x/128`; auxiliary `x/128` |
| 1 | `3R` signed 8-bit regular, then `4A` signed big-endian 16-bit auxiliary | Regular `x/128`; auxiliary `x/32768` |
| 2 | `S` signed big-endian 16-bit values | Regular and auxiliary `x/32768` |

The recovered app has an app-side mixed-channel conversion indexing defect:
when regular and auxiliary groups are both enabled, it reads later auxiliary
outputs from earlier regular source slots. That does not change the wire
layout. A clean raw decoder preserves the field-wise order above rather than
reproducing corrupted app output.

### Sequence behavior

- For `30/31`, the first frame after reset must have sequence 0. Forward gaps
  repeat prior scalars; backward jumps use `(sequence−expected) mod 2^24`.
- For `40/41`, sequence zero re-arms start state. Forward gaps repeat prior
  scalars; a backward jump resets history and synthesizes gap samples from
  zeroed history.
- Synthetic gap timestamps move backwards from frame RTC by integer-divided
  `gap*1000/rate` milliseconds.

## Live-start bodies (reference only)

The machine spec declares no command for these. The stock app sends `a0`
(vibration), `a1` (motion), then `92`; the sensor answers `20`, `21`, and `12`,
each with one status byte. `a0` and `a1` share a 10-byte payload:

| Payload offset | Type | Meaning |
|---:|---|---|
| 0 | `u8` | Channel setting, not the sample frames' channel mask |
| 1–2 | `u16be` | Sampling rate in Hz |
| 3 | `u8` | Sample encoding |
| 4–5 | `u16be` | Pre-impact samples |
| 6–7 | `u16be` | Post-impact samples |
| 8–9 | `u16be` | Detection threshold, unit unknown |

Defaults compiled into the app (payload only):

```text
a0: 01 08 00 01 00 0a 03 f6 00 96
a1: 03 00 40 01 00 20 00 20 00 80
92: 01 03 02 01
```

The stock app truncates the `a1` threshold to its low byte, 0–255.

## Memory transfer layout (reference only)

The machine spec declares no command for these either, and `96` (delete) remains
excluded because it destroys records.

- `94` starts a transfer: start record `u16be`, count `u16be`; response `14`.
- `95` stops it; response `15`. The stock app also sends `95` by itself when it
  rejects a `50` or `51`, unless the transfer was already cancelled.
- `50` describes one record: record index `u16be`, stream flags (bit 0 vibration,
  bit 1 motion), transfer type, then 15 bytes per flagged stream, vibration
  first: RTC[8], channel mask `u8`, rate `u16be` Hz, encoding `u8`, time-sample
  count `u24be`.
- `51` carries data: stream type `u8` (high nibble 0 vibration / 1 motion, low
  nibble substream), chunk index `u8`, then data.
- `5f` ends the transfer with one status byte. Success also requires that all
  requested records arrived.

| Transfer type | Vibration | Motion |
|---:|---|---|
| 1 | Raw | Raw |
| 2 | Compressed | Compressed |
| 3 | Raw | Compressed |
| 4 | Compressed | Raw |

Each raw chunk holds consecutive values of **one** scalar substream, unlike the
time-major live frames. Vibration substreams 1–3 are the enabled channels in
order. Motion substreams 1–3, 4–6, and 7–9 are the three scalars of mask bits 0,
1, and 2, and `a`–`d` are the four auxiliary scalars. For motion encoding 1,
`a`–`d` are signed big-endian 16-bit values and the rest signed 8-bit.

Chunk index `00` starts a stream and `fe` ends it; every other index is the
previous one plus 1. Index `00` is rejected when the stream type repeats the
previous chunk's type, which starts at `00` for each record. Vibration also
rejects a nonzero index when the stream type changes; motion does not. The
compressed bitstream is not decoded.

## Exclusions and verification

Do not infer additional capabilities from the opcode inventory:

- **Derived shot metrics:** excluded. They are computed on the phone from raw
  data, not deserialized as a fixed sensor shot structure.
- **Memory import and `96` delete:** no command declared; only the transfer
  layout is documented. Sync count is read-only and does not authorize a
  destructive next step.
- **`f2` firmware:** excluded. No firmware feature or upload/cancel command is
  declared.
- **Live start/configuration:** no command declared; only the bodies are
  documented. Raw receive framing is not a generic start control; only the safe
  `93` stop is in scope.
- **Generic entities:** none. The storage unit, physical sample axes,
  temperature/voltage units, and shot semantics are insufficiently established.

`device-specs/devices/sony-smart-tennis-sensor.yaml` carries the exact grammar,
response formats, scope, and 15 bounded synthetic vectors.
`tests/test_sony_smart_tennis_sensor_spec.py` independently transcribes the
codec using only the standard library for all algorithms. It checks all 15
vectors, the `N=255` leading-`ff` defect, 10,000 deterministic additional escape
round trips, fragmented/coalesced streams, malformed frames, Identify gating,
RTC/status decoding, and field-wise motion normalization.

The retained audit checker also passed, including its original 15 report frames
and 200,000 escape round trips. Both checkers validate static/synthetic
transcription only. On-wire confirmation still requires an owner-authorized
RFCOMM capture or careful read-only hardware replay; do not use delete or
firmware operations for verification.

## References

- [Sony SSE-TN1W Help Guide](https://helpguide.sony.net/sports/tn1/v1/en/cover/level1_04.html)
- [Sony SSE-TN1W Bluetooth connection guide](https://helpguide.sony.net/sports/tn1/v1/en/contents/TP0000599204.html)
- [Sony official SDK at pinned commit](https://github.com/sony/smarttennissensorsdk/tree/be780ab2d726370b734878fd71ebaa3f9fa5cbbf)
- [SDK Developer's Guide 1.0](https://github.com/sony/smarttennissensorsdk/blob/be780ab2d726370b734878fd71ebaa3f9fa5cbbf/SmartTennisSensor_SDK_Developers_Guide.pdf)
- [Android Bluetooth HCI snoop logging](https://source.android.com/docs/core/connect/bluetooth/verifying_debugging), for future owner-authorized verification
