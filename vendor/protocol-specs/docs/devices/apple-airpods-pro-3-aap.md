# Apple AirPods Pro 3 — Bluetooth Classic AAP

> **Status**: Spec Available (untested; `identify_only`)
> **Protocol**: Bluetooth Classic BR/EDR, raw L2CAP PSM `0x1001` (4097), AAP
> **Manufacturer**: Apple Inc.
> **Manufacturer Status**: Active

## Overview

This is a deliberately bounded specification for the Apple Accessory Protocol
(AAP) control channel on **AirPods Pro 3**. It covers battery and ear-placement
notifications, the current session initialization, and listening-mode changes
with a required device echo. It does not cover audio transport, which continues
to use the host's ordinary Bluetooth audio profiles.

The scoped path is an **already bonded Android host**. The reviewed open Android
clients open an L2CAP socket with its insecure construction property on that
existing bond. “Insecure socket” is a transport API fact, not a recommendation
to remove the bond, turn off encryption, weaken Bluetooth settings, spoof host
identity, or bypass platform permissions.

The catalogue entry remains **`identify_only`** until a dedicated AAP/L2CAP
session handler exists. That is not a generic “Classic is unsupported” claim.
A handler must implement the session gate, SEQPACKET boundaries, strict parsers,
and matching listening-mode echo before it exposes controls. The YAML declares
no generic entities.

Machine-readable spec: `device-specs/devices/apple-airpods-pro-3-aap.yaml`.

## Hardware and exact scope

| Component | Covered model numbers |
|---|---|
| AirPods Pro 3 earbuds | **A3063, A3064, A3065** |
| MagSafe Charging Case | **A3122** |

Apple's [identification guide](https://support.apple.com/en-us/109525) establishes
these numbers and the 2025 generation. The
[Pro 3 technical specifications](https://support.apple.com/en-us/125135) list an
H2 chip, USB-C case, and Bluetooth 5.3, but those facts also describe other
AirPods generations and do not identify Pro 3.

**Manual model selection is required.** Do not auto-detect Pro 3 from a shared
AirPods name, H2, USB-C, the Connect Response, or the battery/listening layouts.
Those layouts are shared with Pro 2. Automatic selection waits for a separately
reviewed, redacted model-number fixture and a parser that does not reproduce
serials, per-device UUIDs, keys, or other private identity material.

## Initial setup and pairing

| Property | Value |
|----------|-------|
| Setup required | Ordinary Bluetooth bonding before AAP |
| Method | `bt_classic_pairing`, then a dedicated L2CAP session handler |
| Security mode | Unknown; not inferred from the reviewed sources |
| Bonding | Required for this scoped path |
| Network credentials | None; there is no Wi-Fi join or cloud provisioning |
| Confidence | Medium: Apple procedure plus open clients; not replayed here |

Apple's current
[non-Apple pairing guide](https://support.apple.com/en-mt/guide/airpods/dev499c9718b/web)
gives this **Pro 3-specific** procedure:

1. Check the model numbers and manually select Pro 3 only for the models above.
2. With the earbuds inside, open the case and hold it next to the Android host.
3. **Double-tap the front of the case** until the status light flashes white.
4. Select the earbuds in Android Bluetooth settings and complete ordinary bonding.
5. On that existing bond, open L2CAP PSM `0x1001` with the reported insecure
   socket property and run the initialization below. Do not change host security
   settings or request private-key material.

The pairing and AAP flows are both `verified: false` in the YAML: Apple is the
basis for the physical procedure, and this project has not run it. Do **not** use
the rear setup-button procedure for older AirPods generations.

**Unpairing/recovery:** closing competing AAP clients is the first step. For
pairing recovery, forget the earbuds in the host's Bluetooth settings and pair
again. That host-side action is not represented as a device-side factory reset.
The number of concurrent control connections and device-side pairing-list
behavior remain unknown.

**Rebinding to a new Android host:** pair with the same front-case gesture,
manually select Pro 3 on that host, and start a fresh session. A router/network
rejoin does not apply, and a factory reset is not required merely to change
clients.

## Factory reset

Apple's [current reset guide](https://support.apple.com/en-us/118531) has a Pro 3
path using three front-case double-taps. It is `verified: false` here, with Apple
as its basis:

1. Put both earbuds in the case, close the lid, and wait **30 seconds**.
2. Open the lid. If an already paired Apple host offers **Forget This Device**,
   use it; otherwise continue.
3. With the status light on, double-tap the front of the case.
4. When the light flashes white, double-tap again.
5. When the light flashes faster, double-tap a third time.
6. The light then flashes **amber, followed by white**. Reconnect afterward.

Apple does not enumerate every item cleared in the cited steps. Do not substitute
an older generation's rear-button or 15-second reset procedure.

## Transport and host compatibility

| Host | Verdict for this Classic AAP path |
|---|---|
| Android, already bonded | Reported compatible; socket API depends on Android release and needs a dedicated handler |
| iOS/iPadOS CoreBluetooth | **Incompatible**: no application API for Classic BR/EDR L2CAP PSM sockets |
| macOS | Outside the CoreBluetooth verdict; IOBluetooth is a different stack |

This is raw **L2CAP**, not RFCOMM/SPP and not BLE GATT. No SDP UUID is needed for
the fixed PSM. CAPod uses the current Android socket route where available and a
platform-specific fallback on older releases; the specification does not claim a
universal public API on every Android version.

BLE Proximity Pairing is a separate deferred surface. No BLE advertisement
matcher, GATT service, or BLE AAP tunnel is declared.

## Session initialization

Send exactly these frames in order. Every row is one complete L2CAP **SEQPACKET
SDU**, not a byte-stream fragment.

| Order | Purpose | Exact frame |
|---|---|---|
| 1 | Connect, version 1.2, features zero (16 bytes) | `00 00 04 00 01 00 02 00 00 00 00 00 00 00 00 00` |
| 2 | Required successful response (18 bytes) | `01 00 04 00 00 00 01 00 03 00 00 00 00 00 00 00 00 00` |
| 3 | Current notification filter 1 | `04 00 04 00 0f 00 ff ff ef ff` |
| 4 | Current notification filter 2 | `04 00 04 00 0f 00 ff ff ff ff` |
| 5 | Current InitExt, D7 | `04 00 04 00 4d 00 d7 00 00 00 00 00 00 00` |

The Connect Response must be exactly 18 bytes with type `0x0001`, service
`0x0004`, and status zero before the client continues. The retained response
reports version 1.3 and zero features, but the same response exists in Pro 2
vectors and is not Pro 3 identity.

Only after the successful response and all three initialization writes is the
session valid for `set_listening_mode`. Disconnect, reconnect, or a failed
Connect Response invalidates it. Do not send private-key/IRK/ENC requests. Do not
spray historical notification-filter or InitExt alternatives: their capability
bits are not sufficiently understood to use them as negotiation.

## Packet framing

The common four-byte header is:

| Offset | Type | Meaning |
|---|---|---|
| 0 | `uint16` little-endian | Packet type: `0` Connect, `1` Connect Response, `4` Message |
| 2 | `uint16` little-endian | **Service**, `0x0004` for this bounded surface |
| 4 | `uint16` little-endian | Message opcode, present on type-4 Messages |
| 6 | opcode-specific | Payload through the end of this SDU |

**Bytes 2–3 are service, not payload length.** For example, the 22-byte battery
frame below has service value 4; treating that field as a length would wrongly
produce an 8-byte frame. Read one complete SDU and parse one frame. Do not apply
RFCOMM stream reassembly, concatenate frames, or use the separate test-only
length-framing idea found in one upstream client.

Connect is exactly 16 bytes: header, `major:u16le`, `minor:u16le`, and
`features:u64le`. Connect Response is exactly 18 bytes: header, `status:u16le`,
`major:u16le`, `minor:u16le`, and `features:u64le`.

## Notifications

### Battery — Message `0x0004`

The payload is one count byte followed by **exactly `count` five-byte entries**:

| Entry offset | Meaning |
|---|---|
| 0 | Component: `1` single, `2` right, `4` left, `8` case |
| 1 | Reserved; `01` in retained examples, meaning unknown |
| 2 | Integer percent, valid only from 0 through 100 |
| 3 | Charging: `0` undefined/transient, `1` charging, `2` not charging, `4` disconnected, `5` optimized charging |
| 4 | Reserved; `01` in retained examples, meaning unknown |

Require payload length `1 + 5 * count` before publishing anything. Reject a
missing count, truncated entry, false count, or trailing byte. If a component's
percentage is above 100, **omit that component** while retaining other valid
entries; never clamp it to 100 or display 101–255 as charge. Unknown component
or charging codes remain unknown rather than being reassigned.

This **upstream capture-attributed Pro 3 vector** is not a project capture:

```text
04 00 04 00 04 00 03 04 01 50 05 01 02 01 4F 05 01 08 01 30 01 01
```

It decodes to left 80% optimized charging, right 79% optimized charging, and case
48% charging. Optimized charging state `5` also occurs on Pro 2 and is not a Pro 3
identifier.

### Ear placement — Message `0x0006`

The payload is **exactly two bytes**, primary placement followed by secondary
placement: `0` in-ear, `1` out-of-ear, `2` in-case. Reject shorter or longer
payloads. Primary/secondary are not relabelled left/right without more evidence.

Two upstream capture-attributed Pro 3 examples are:

```text
04 00 04 00 06 00 00 02    # primary in-ear, secondary in-case
04 00 04 00 06 00 01 02    # primary out-of-ear, secondary in-case
```

## Listening mode

On a valid session, `set_listening_mode` uses Message `0x0009`, control `0x0D`,
and the exact payload `[0d][mode][00 00 00]`:

| Mode | Value |
|---|---|
| Off | `1` |
| Active Noise Cancellation | `2` |
| Transparency | `3` |
| Adaptive | `4` |

For Transparency, the complete frame is this upstream capture-attributed Pro 3
vector:

```text
04 00 04 00 09 00 0d 03 00 00 00
```

A socket write is **not success**. Require an 11-byte device report with the same
control ID, the **matching mode**, and three zero padding bytes. A mismatched
echo, malformed report, or timeout leaves the resulting state unknown. A valid
unsolicited report for another mode updates state but does not acknowledge the
write. No other settings write is declared.

## Evidence boundaries and deferred work

The transport and layouts converge across the pinned
[CAPod](https://github.com/d4rken-org/capod/tree/d7817d713691fa7601256eef6bdbdcf2cf0e8426)
and
[LibrePods](https://github.com/librepods-org/librepods/tree/89356c08cea3db0b6b54792d9329d09a87cc85fa)
implementations. The Pro 3 examples come from
[CAPod's Pro 3 AAP session tests](https://github.com/d4rken-org/capod/blob/d7817d713691fa7601256eef6bdbdcf2cf0e8426/app/src/test/java/eu/darken/capod/pods/core/apple/aap/devices/airpods/AirPodsPro3AapSessionTest.kt).
They are **upstream capture-attributed**, not raw captures independently reviewed
by this project. Independent standard-library tests reproduce the safe vectors
and reject malformed inputs; they do not establish device acceptance.

Deliberately deferred:

- BLE Proximity Pairing and any BLE autodetection;
- heart-rate transport, samples, commands, and any standard BLE Heart Rate
  Service claim;
- Adaptive Audio Noise `0x2E`, whose direction conflicts between sources;
- Dynamic End of Charge `0x3B`, whose boolean semantics remain an assumption;
- case-information requests and response fields;
- firmware metadata/update/recovery as a supported control (see the observed
  A3122 relay below);
- MagicPairing, private-key/IRK/ENC requests, and all key distribution;
- identity-message parsing and every other settings write.

The independent test is `tests/test_airpods_pro_3_aap_spec.py`.

## More of the protocol, and how sure we are

The open clients know more than the commands above. The YAML lists it under
`protocol_details.less_certain_surface`, so that you can use it. None of it is a
declared command.

- **Well supported, not seen by us:** controls for ear detection (`0x0A`),
  noise cancelling with one earbud (`0x1B`), Personalized Volume (`0x26`),
  Conversation Awareness (`0x28`) and sleep detection (`0x35`). All use 1 for on
  and 2 for off. Conversation events come as message `0x004B`.
- **Two sources disagree:** Adaptive Audio noise (`0x2E`, 0 to 100).
  LibrePods says that 100 filters most. CAPod sends the opposite number.
- **Guesses:** the charge limit (`0x3B`, where only the value 1 was seen), the
  press bits of `0x39`, and the heart-rate messages (`0x0017`), which come from
  an experimental branch of LibrePods.
- **Meaning not known:** the case information reply (`0x0023`) and the charge
  message `0x0059`.

## Linux observations on one Pro 3 pair

Six Calvados session logs from one bonded pair on CachyOS (earbuds on
9B47) give a second set of examples. The Android initialization above and
the catalogue's manual selection rule remain unchanged.

### Session order

All six logs start with the Connect and successful Connect Response shown
above. The next two writes were InitExt D7 and then the all-ones filter
(rows 5 and 4, in that order). The host did not send row 3. All six sessions
received battery, ear placement and Device Information messages. This
documents a working Linux sequence for those notifications. The logs do
not establish which writes are necessary or whether listening-mode changes
work with this sequence.

### Device Information — Message `0x001D`

Each received message began with `04 00 04 00 1D 00`. In these six examples
the payload started with `02 DC 00 04 00`, followed by a NUL-terminated
name and then the NUL-terminated model. Only the model field is reproduced
below. These fragments cannot be replayed as complete frames.

| Model | Model field including terminator | Sessions |
|---|---|---:|
| A3063 | `41 33 30 36 33 00` | 2 |
| A3064 | `41 33 30 36 34 00` | 4 |

The name can vary in length. Do not locate the model at a fixed offset or
log the surrounding identity fields. In separate checks on fresh connections,
[Model Number and Firmware Revision over Classic ATT](https://github.com/labodj/calvados/blob/af1243c3eece266768e94b3215cf9444f3ecc7e3/docs/uarp.md#airpods-pro-3-on-linux)
agreed with the reported model and firmware train on both sides. A3065 was
unavailable. The meaning of the five prefix bytes across builds is open.

### Ear placement and battery

Of 37 received `0x0006` reports, 11 had secondary value `03`. The table
uses byte 2 (zero-based) of the most recent `0x0008` payload on the same
connection. Each of those payloads was four bytes long.

| Prior `0x0008` byte 2 | `0x0006` payloads (primary, secondary) | Count |
|---|---|---:|
| `00` | `02 03` (9), `01 03` (2) | 11 |
| `01` | `02 02` (21), `01 02` (3), `01 01` (2) | 26 |

The correlation suggests checking peer availability in a controlled test.
Keep `03` unknown and preserve the primary placement. These observations
cannot distinguish disconnection from a temporarily unavailable reading.

One battery message reported a right earbud level of `FF` even though its
charging state was `01`. The existing percentage rule drops just that entry.

```text
04 00 04 00 04 00 03 04 01 64 01 01 02 01 FF 01 01 08 01 64 01 01
```

In a separate USB-C unplug/replug test, both earbuds stayed at 100% in
state `01`. Only the case changed from `01` to `02` and back. Earbud
charging alone cannot confirm external power to the case.

## Observed A3122 firmware relay (research, not an exposed control)

An independent [Calvados A3122 hardware run](https://github.com/labodj/calvados/blob/5914508/docs/a3122-case-relay.md)
updated one AirPods Pro 3 charging case from running version `8.1.34.0`
(`8B34`) to `9.1.47.0` (`9B47`) on CachyOS. Both earbuds were docked, the
case was connected to USB-C power, and a paired primary earbud carried UARP
messages to downstream endpoint `1` over the bonded Classic AAP connection.
The host selected Apple's A3122 archive and checked it against the catalog
digest before offering it. Apple's A3064 earbud archive was also an input, but
only for a temporary hold offer to the primary earbud (step 1); it was never
installed.

| Order observed in this run | UARP exchange |
| --- | --- |
| 1 | Before any case offer, the Calvados case mode used for this run offers the A3064 earbud image to the primary earbud with an advertised version bump and serves no more than 10% of its original FTAB. The offer exists to keep the Bluetooth link up across lid closure; it is never completed or staged, and Calvados retires the hold after about 30 minutes. |
| 2 | Query the running version (accessory-info tag `5`) on the observed case endpoint `1`, then offer the A3122 `9B47` SuperBinary. Tag `5` alone cannot identify a model. |
| 3 | Serve the case's requested stock ranges. It requested the first `206` original bytes of the `ROSE` payload and later the remainder; do not substitute a synthetic header. |
| 4 | After the verified `ROSE` response, read the case-originated dynamic `IM4M` asset. Its per-device challenge supplied the fields needed for an official Apple Rap signing request. |
| 5 | Offer the returned Rap ticket as a dynamic UARP asset and serve the ranges requested by the case. The accessory reported staging of Rap and then the parent stock asset; the host acknowledged each processing notification (`0x09` → `0x0F`). |
| 6 | In the **same downstream session**, send Apply Staged Assets (`0x0A`). The case replied with `0x0B`, status `0`, flags `1` (success). |
| 7 | After the case restarted, make a **new read-only** accessory-info query. Tag `5` returned active version `9.1.47.0`, tag `6` returned `0.0.0.0`, and tag `8` returned error fields `0/0`. This readback, rather than the Apply response alone, establishes the installed version. |

The ordering above is an observation of this A3122/9B47 session, not a rule
for other releases or case models. Calvados tests both `IM4M`-before-`ROSE`
and `IM4M`-after-`ROSE` handling offline; only the latter was observed on this
case. No challenge body, nonce, ticket or device identifier is included.
The case temporarily failed USB enumeration after Apply, then reappeared as
the Charging Case HID device on another port of the same host; the cause of
the first USB errors was not established.

In [later checks on the same pair](https://github.com/labodj/calvados/blob/af1243c3eece266768e94b3215cf9444f3ecc7e3/docs/uarp.md#a3122-after-the-update-observed-12-december-2026),
the primary and case both negotiated UARP 6 on 9B47. During the earlier
case update the primary had negotiated 6 and the case 5. Treat each endpoint
separately. When offered their respective installed builds, both echoed
the offer (`0x0D`) but neither requested data. Processing notifications
(`0x09`) carried flags `0x0003` on A3063 and `0x0202` on A3122. An echo
alone cannot confirm that a transfer will start.

Firmware writes are **not** declared as a supported command in this AAP spec.
Flashing can leave a case unusable, and a general recovery procedure has not
been verified; this research note and its linked implementation are provided
without a warranty of successful updates on other units.
