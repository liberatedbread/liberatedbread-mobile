# LOOI Robot L-01

> **Status**: Identify-only — source-derived spec, untested on hardware
> **Protocol**: BLE GATT
> **Manufacturer**: TangibleFuture (Dongguan) Intelligent Hardware Co., Ltd. (active)

## Overview

LOOI Robot L-01 is a smartphone-docked desktop companion with a motorized
base. This page covers only the local BLE base protocol. Accounts, cloud chat,
speech, vision, camera/microphone and face/voice processing are outside scope.

The machine-readable spec is
[`looi-robot-l01.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/looi-robot-l01.yaml).
Unqualified behavior below comes from static analysis of **LOOI 2.10.0,
Android versionCode 59**, on 2026-11-27. No robot was connected, driven,
reset, charged through software or updated. Community observations and exact
versions are identified separately.

**The generic consumer remains `identify_only`.** It has no attended
motor/sequence handler, version-aware telemetry dispatcher or OTA state
machine. Read-only identification and telemetry do not authorize generic
writes. No movement/sequence entity is a locator or unattended button.

## Hardware and manual

| Property | Value |
|----------|-------|
| Model | LOOI Robot L-01 |
| FCC ID | `2BLAY-01`, user-manual document `7711148` |
| Radio covered here | BLE |
| Sensors named by the manual | 3D ToF, touch, obstacle and cliff sensors |
| Battery / charging | 6000 mAh; USB-C (9 V / 2 A); wireless output 15 W per the FCC manual but 10 W max per the retail manual (unresolved) |
| Companion app | LOOI; protocol facts versioned to Android 2.10.0 / versionCode 59 |

The [six-page FCC-hosted L-01 manual](https://fccid.io/2BLAY-01/User-Manual/Users-Manual-7711148.pdf)
was retrieved and checked. It covers official activation, charging and safety,
not the BLE byte protocol or a factory reset. The 28-page retail manual
(English and Chinese) was also checked and documents no factory reset either.

The retail manual describes two separate indicators:

| Indicator | Signal | Meaning |
|-----------|--------|---------|
| Front light bar | Green, flashing rapidly | Charging |
| Front light bar | Red, flashing rapidly | Low power |
| Front light bar | Yellow, flashing rapidly | Pairing |
| Front light bar | White, flashing rapidly | Awake |
| Front light bar | Cyan, steady | Working mode |
| Near the charging port | Red | Charging |
| Near the charging port | Green | Fully charged |
| Near the charging port | Flashing red and green | Incompatible power adapter |

## Initial setup, pairing and rebinding

| Property | Value |
|----------|-------|
| Local BLE provisioning | None; `ble_direct` (medium confidence) |
| First use | Connect a 9 V / 2 A USB-C adapter (not included) to activate the robot, per the retail manual |
| Full vendor activation | Official app/account, front-button tap, then phone attachment per the FCC manual |
| Vendor-app pairing mode | Hold the front touchpad for 2 seconds until the front bar flashes yellow rapidly (retail manual; not tested here) |
| BLE pairing required | No in the working community direct client; current firmware not retested |
| Security mode / bonding | No pairing in that client / optional bonding behavior unknown |
| Wi-Fi credentials or app-layer token | None for the documented local operations |
| Automatic discovery | Deliberately disabled; manual L-01 and GATT confirmation required |

Wake the base with the front button, close the vendor app, and use `LOOI` only
as an advertised-name hint. Manually confirm an L-01, then enumerate the full
robot service before any write. Read versions and state first. No `FEDA`
activation write is part of this setup.

The official 2.10.0 app scans for the exact names `LOOI Robot` and
`MEOW_MEOW_BOT`. For a robot it does not already know, it also waits for the
pairing-mode hold, which it recognizes when byte 4 of the manufacturer-specific
data (zero-based, after the 2-byte company ID) equals 1. The community client
documents no such step, and whether the robot itself enforces it is unknown.

If a new robot cannot be found, try connecting it to power first: it may not
have been activated yet.

Actual simultaneous-central and bonding limits are unknown. If a connection
fails, close the other client, restart host Bluetooth if needed and wake the
base again. Forget a host-created bond in OS settings if one exists; that is
not a device factory reset.

**Factory reset: unknown.** Neither the FCC nor the retail manual documents a
reset procedure or cleared-state list. Front-button activation, power cycling, disconnecting,
movement neutral and sequence stop are not factory resets. Do not experiment
with button combinations on a motorized base.

**Rejoining a new host:** stop motion/sequences, send movement neutral when an
attended session is active, disconnect the old client, and repeat manual
model/GATT confirmation. There is no Wi-Fi membership or router credential to
rejoin, and no factory reset is needed.

## Connection and GATT map

The current app reads firmware/hardware versions, four cliff bytes, two evade
bytes, battery/power and phone-dock state, then enables telemetry and log
notifications. This profile requires only the telemetry subscription; the log
protocol is unmapped and its subscription is optional. The reviewed current
connection path does **not** show the community `FEDA 01` / `FEDA 03`
activation sequence.

Current short writes use a serialized per-characteristic limiter configured
with arguments 1 and 20. Their timing units were not established. This is not
evidence for the community ~30 ms movement heartbeat or a universal sequence
interval.

| Characteristic | Operation | Current-app payload |
|----------------|-----------|---------------------|
| `00002a27-0000-1000-8000-00805f9b34fb` | read | Three firmware bytes rendered `major.minor.patch` |
| `00002a28-0000-1000-8000-00805f9b34fb` | read | Three hardware bytes rendered `major.minor.patch` |
| `0000fed0-0000-1000-8000-00805f9b34fb` | write | Two signed movement bytes |
| `0000fed1-0000-1000-8000-00805f9b34fb` | write | One-byte absolute head form or two-byte speed form |
| `0000fed2-0000-1000-8000-00805f9b34fb` | write | Boolean light `00` / `01` |
| `0000fed4-0000-1000-8000-00805f9b34fb` | read | Byte 0: exactly `01` means phone attached |
| `0000fed5-0000-1000-8000-00805f9b34fb` | read | Four active-low cliff/contact bytes |
| `0000fed6-0000-1000-8000-00805f9b34fb` | read | Two unsigned raw evade bytes; units unknown |
| `0000fed8-0000-1000-8000-00805f9b34fb` | read | Battery percent, external-power flag |
| `0000fed9-0000-1000-8000-00805f9b34fb` | notify | Multiplexed telemetry |
| `0000feda-0000-1000-8000-00805f9b34fb` | write | Wireless charge `03` enable / `04` disable |
| `0000fe00-0000-1000-8000-00805f9b34fb` | write | Indexed/numbered action-sequence fragments |
| `0000fef0-0000-1000-8000-00805f9b34fb` | notify + request path | Enabled at connection; complete framing unmapped |

These characteristics belong to robot data service
`000000ff-0000-1000-8000-00805f9b34fb`; the version characteristics belong to
standard Device Information service `0000180a-0000-1000-8000-00805f9b34fb`.
The app also reads manufacturer string
`00002a29-0000-1000-8000-00805f9b34fb`. Its exact returned text was not
captured and no per-unit identity value belongs in public examples.

The UUID map comes from static analysis, not a fresh GATT enumeration. Check
actual ATT properties, including write-response mode, on the unit.

## Attended controls

### Movement and head

`0000fed0-0000-1000-8000-00805f9b34fb` takes exactly `[forward, veer]`, each
a signed byte. For each normalized app input `x` in `-1.0..1.0`, the raw value
is `trunc(x * 127)` toward zero, encoded as two's-complement int8. Reject
out-of-range inputs instead of allowing wrap. Neutral is `00 00`; the app's
mapping produces `-127..127`, not `-128`.

| Forward / veer input | Wire bytes |
|----------------------|------------|
| `1.0 / -1.0` | `7f 81` |
| `-1.0 / 1.0` | `81 7f` |
| `0.5 / -0.5` | `3f c1` |
| `0.0 / 0.0` | `00 00` |

`0000fed1-0000-1000-8000-00805f9b34fb` has two forms:

- Absolute: one byte `trunc((1-a) * 255)` for normalized `a` in `0..1`.
- Angular speed: `[00, int8(trunc(-s * 127))]` for normalized `s` in `-1..1`.
  The fixed `00 00` form is the head-speed stop; it does not move
  to a calibrated center or stop the tracks.

Physical angle/speed units, directions, calibrated limits and reliable head
position feedback are unknown. The community's observed `5a` center is not a
current-app center command.

Movement and both head actuation forms are **attended operations**.
The fixed movement stop `00 00` and head-speed stop `00 00` remain
always-available recovery actions. Use a clear level surface away from edges,
pets, liquids and fragile objects. The retail manual warns that the robot
cannot recognize transparent or dark tables and may fall from them. Keep a hand near the base, start
neutral/low, provide a visible deadman stop, and send movement neutral on
shutdown or write/heartbeat failure. Do not hard-block the tracks.
Cliff/contact telemetry is not proven collision avoidance, odometry or stall
detection.

### Light and wireless charging

The current app writes only Boolean `00` off and `01` on to
`0000fed2-0000-1000-8000-00805f9b34fb`. A community client accepts other
`0..255` brightness-like values on its tested firmware. That is a different,
version-dependent observation and is not exposed as a current brightness
command.

For `0000feda-0000-1000-8000-00805f9b34fb`, current byte `03` enables and `04`
disables wireless charging. Enable is an attended command, not
connection activation. Disable is a fixed recovery action.
Confirm the phone is correctly seated and the charging surface unobstructed;
monitor initial use and disable charging if placement, temperature or behavior
is unexpected. No charging-state readback or persistence behavior is
established.

The profile requires these fixed recovery commands to remain immediately
accessible during attended sessions, without extra confirmation or
caller-supplied parameters:

| Recovery action | Exact payload |
|-----------------|---------------|
| Movement stop | `00 00` on `0000fed0-0000-1000-8000-00805f9b34fb` |
| Head angular-speed stop | `00 00` on `0000fed1-0000-1000-8000-00805f9b34fb` |
| Sequence stop | `00 00 01 ff 00 01` on `0000fe00-0000-1000-8000-00805f9b34fb` |
| Wireless-charge disable | `04` on `0000feda-0000-1000-8000-00805f9b34fb` |

## Telemetry

For `0000fed9-0000-1000-8000-00805f9b34fb`, byte 0 is the packet type. Require
the stated lengths, reject short packets and preserve unknown/trailing data as
raw. The direct battery layout is `[percent, external_power]`; for example
`4a 01` means 74% with external power present, not proof of active charging.

Direct cliff reads and telemetry type `01` use front-left, front-right,
back-left, back-right order. **Zero means triggered/no surface; nonzero means
not triggered.** Thus `01 00 01 01 00` reports front-left and back-right
triggered.

| Type | Length | Official 2.10.0 mapping |
|------|--------|-------------------------|
| `01` | 5 | Four active-low cliff/contact bytes |
| `02` | 3 | Unsigned evade-left/evade-right raw bytes; units unknown |
| `05` / `06` | 1 | Phone attached / removed event |
| `07` | 2 | Sequence-completion callback number in byte 1 |
| `08` | 2 | Battery percent in byte 1 |
| `09` / `0a` | 2 | Left/right touch: `01` pressed, `00` released |
| `0b` | 2 | External power: `01` present, `00` absent |
| `0e` | 2+ | App reads bytes 1–2 as uint16 little-endian distance, labelled mm, ignoring 0; physical meaning unconfirmed, keep raw bytes |
| `12` | 3 | Byte 1 zero; byte 2: 0 click, 1 double-click, 2 long-click |

### Versioned type `02` and `0e` conflict

The official 2.10.0 mapping treats `02 ff b2` as unsigned raw values 255 and
178 named evade-left/right. The retained community decoder instead interprets
the same bytes as signed IMU-like axes `-1` and `-78`. Those interpretations
must not be merged or published simultaneously. Unknown firmware yields raw
bytes only; select a decoder only with matching app/firmware evidence.

The current app reads the first two type `0e` payload bytes as a uint16
little-endian distance, labels it millimetres and ignores 0, so `0e 42 00` is
66. The community instead describes motion-correlated values and a
sentinel-like `ff ff`. The accuracy and physical meaning are unconfirmed, and
no IMU, attitude or odometry scalar is established. Keep the raw bytes.
Do not use these packets for safety stops or precise movement estimates.

## `FE00` action sequences

`0000fe00-0000-1000-8000-00805f9b34fb` writes are at most 20 bytes. Each begins
`[fragment_index:u8, sequence_number:u8]`. Fragment index starts at zero and
increments; sequence number stays constant across one sequence and wraps
modulo 256.

Walk complete input records in order. Records are 3 bytes normally and 6 bytes
when record byte 2 is in `5..11` inclusive. Append a whole record only when it
fits; otherwise emit the current fragment at actual length, start the next
header and place the record there. Never split a record or zero-pad a final
write. Send fragments sequentially after each write succeeds, and stop after
the first failure. Increment sequence number after complete success or
partial failure.

The retained sanitized `NECK DOWN+FORWARD` vector reproduced exactly offline:

```text
records:   00 00 01 00 32 03 0a 0a 01 0a 32 03 0f 0a 01 0f 2a 03
fragment:  00 00 00 00 01 00 32 03 0a 0a 01 0a 32 03 0f 0a 01 0f 2a 03
```

The fragment is 20 bytes with fragment index 0 and sequence number 0. This
checks framing only; it is not authorization to replay motion.

Sequence completion arrives as telemetry type `07` with the transmitted
number. Stop increments/invalidates the client's callback number, then sends
the special fixed six-byte payload:

```text
00 00 01 ff 00 01
```

This special stop payload is not passed through ordinary record
fragmentation. Send movement neutral separately when motor stop is required.

The complete action catalog, record-field meanings, LED colors and firmware
compatibility are unknown. Playback is therefore attended,
allowlisted dedicated-handler behavior only. Arbitrary user- or model-generated
records and generic unfragmented writes are not supported.

## OTA transport — advanced only

OTA service `00008018-0000-1000-8000-00805f9b34fb` contains:

| Characteristic | Role |
|----------------|------|
| `00008020-0000-1000-8000-00805f9b34fb` | Image-data writes and sector-ACK indications |
| `00008021-0000-1000-8000-00805f9b34fb` | Progress UUID; properties/payload unmapped |
| `00008022-0000-1000-8000-00805f9b34fb` | Command writes and command-ACK indications |
| `00008023-0000-1000-8000-00805f9b34fb` | Custom UUID; role/payload unmapped |

The recovered app requests MTU 517 and starts indication subscriptions on
both data and command. It records the three outcomes and reports a
partial-setup error if any failed, but after all three attempts complete its
reviewed path still falls through to START.

**This profile deliberately uses a stricter independent-client requirement:**
MTU 517 negotiation and both indication subscriptions must all succeed before
START. Clean up partial setup and never reproduce the app's error-then-START
fall-through. Cleanup restores MTU 23 and stops those subscriptions. Host
cleanup is not evidence of device recovery.

### Command CRC and packets

Every command is 20 zero-filled bytes:

| Offset | Meaning |
|--------|---------|
| 0–1 | Command ID, uint16 little-endian |
| 2–17 | Payload, zero-padded; at most 16 bytes |
| 18–19 | CRC16 over bytes 0–17, uint16 little-endian |

CRC parameters are polynomial `0x1021`, initial value `0x0000`, no input or
output reflection and final XOR zero. For each byte, XOR it into the high CRC
byte, then run eight MSB-first polynomial steps. ASCII `123456789` produces
check value `0x31c3`.

START ID 1 carries total file size uint32 little-endian in bytes 2–5. END ID 2
has no payload. ACK ID 3 carries acknowledged command ID uint16 little-endian
at 2–3 and status at 4–5; 0 accepts and 1 refuses. Send data only after an ACK
of START with accept status. The app's command-CRC validation is optional and
firmware enforcement is unknown; an independent client should always generate
and validate it.

Exact synthetic vectors:

```text
START, 4096 bytes: 01 00 00 10 00 00 00 00 00 00 00 00 00 00 00 00 00 00 bb be
END:               02 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 43 f0
START accepted:    03 00 01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 56 a8
```

### Sectors, fragments and ACKs

Read the image into actual-length 4096-byte sectors without padding. Read up
to 460 data bytes at a time:

- Non-final: `[sector_index:u16le][fragment_index:u8][data]`. Indices begin at
  0 and increment while more sector data remains.
- Final: `[sector_index:u16le][ff][remaining data][sector_crc:u16le]`. Final
  index is `ff`, including when the final read is a full 460 bytes. CRC covers
  only actual sector data, not headers.
- After each final fragment, insert an **internal zero-length marker**. It is
  not written. Wait for that sector's ACK before continuing.

A sector ACK is at least four bytes: sector index uint16 little-endian, then
status uint16 little-endian. Require indexes 0, 1, 2… in order. Status 0
continues; 1 is CRC error, 2 sector-index error, 3 payload-length error; all
abort. Status 2 may carry the expected index at bytes 4–5. Unknown status,
wrong index, malformed packet or timeout aborts rather than guessing.

For the synthetic 12-byte sector `00 01 … 0b` at index 2, CRC is `0xf28a` and
its complete final fragment is:

```text
02 00 ff 00 01 02 03 04 05 06 07 08 09 0a 0b 8a f2
```

After the final successful sector ACK, send END. The current app treats a
successful END write as completion. **That is not proof of image verification,
installation or a successful boot.**

No package source, accepted image format, signature/authentication,
anti-rollback, final device verification, distinct bootloader/update mode or
interrupted-update recovery was established. The transport CRC is not a
firmware signature. Do not attempt an update from this transport description
without a trusted model-matched image and independently established recovery.

## Validation and evidence boundaries

`tests/test_looi_robot_l01_spec.py` independently transcribes the documented
algorithms using the Python standard library. It checks the CRC check value,
exact sanitized sequence vector and record boundaries, movement scaling,
battery and active-low parsing, OTA command packets, 460-byte fragmentation,
sector CRC, final indexes and ACK outcomes. Vectors are sanitized or synthetic
and identify no real unit.

The FCC manual and two pinned open-source community projects are linked from
the spec. The retained official-app analysis and offline verification log are
research evidence, not shipped artifacts and not hardware verification. No
APK, decompiled tree, firmware image, account token, personal data, device
serial or real per-unit address is included.

## References

- [LOOI Robot L-01 user manual — FCC ID 2BLAY-01](https://fccid.io/2BLAY-01/User-Manual/Users-Manual-7711148.pdf)
- [Vendor product page](https://looirobot.com/products/looi-robot)
- [andrey-tut/LOOI-Robot, pinned community implementation](https://github.com/andrey-tut/LOOI-Robot/tree/aade49d2e94894d12a8b8c5459afcd28267aad7b)
- [neoreo-dev/looi-soopercharged, pinned sequence evidence](https://github.com/neoreo-dev/looi-soopercharged/tree/d5a53cc21b4aa6712c908b56d687fc7ada601d90)
