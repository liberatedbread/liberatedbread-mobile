# UREVO Walking Pad

> **Status**: In Progress (frame grammar + command set recovered from the app binary; nothing hardware-confirmed yet)
> **Protocol**: BLE
> **Manufacturer**: UREVO (urevosports.com)
> **Manufacturer Status**: Active — cloud-independence spec, not an abandonment rescue

## Overview

UREVO's under-desk treadmills / walking pads (SpaceWalk, Strol, CyberPad
retail families; model numbers seen in the app: URTM012, URTM018, URTM022,
URTM023, URTM024, URTM029, URTM030, URTM041, SYWP006) are controlled over
local BLE by the official UREVO app (`com.urevo.app`, Flutter). The app
routes account, workout history, OTA and per-model metadata through the
UREVO cloud; the control plane itself is plain BLE GATT with no pairing or
authentication visible in any treadmill code path.

The app's BLE protocol-selection layer covers treadmills with two protocols.
It checks the advertised name first, so a `URTM*` / `SYWP*` pad always uses
the UR protocol, even if it also advertises `0x1826`:

| Class | Identification | Transport | Frame grammar |
|-------|----------------|-----------|---------------|
| FTMS | Advertised service `0x1826` on any other name; the names these models use are unknown | Standard Fitness Machine Service | Standard FTMS 1.0 |
| UR proprietary | Name prefixes `URTM*` / `SYWP*` | Service `0xFFF0` (write `0xFFF2`, notify `0xFFF1`); every model except URTM018 also has `0xFEE0` (write `0xFEE2`, notify `0xFEE1`) for version queries | Frame A (`02 … 03`, XOR-0x5A checksum, cmd class `0x53`) + Frame B (`5A A5 …`) |

Two corrections to earlier versions of this page. The UR endpoints are
constants in the app; they are not missing from it. And command class `0x44`,
once listed here as a third "FT" treadmill protocol, is UREVO's exercise-bike
protocol (names `TF04-S201-3181` and `URSB005`), so it is out of scope. Do not
send `0x44` frames to a treadmill.

**KingSmith cross-check**: no relationship. The KingSmith WiLink service
`0xFE00`, ODM characteristic `d18d2c10-…` and supplement service
`24e2521c-…` are all absent from the UREVO binary, and the frame grammars
share nothing. The only overlap is that both brands ship FTMS-generation
models. UREVO gets its own spec.

The same app also drives UREVO massagers (`UCRM*` names, services `0xFFF0`
and `0xFEE0`) and smart scales (a separate scale handler and factory matcher
key `55525753` = ASCII "URWS") — out of scope here.

## Hardware

| Property | Value |
|----------|-------|
| Models | URTM012/018/022/023/024/029/030/041, SYWP006 (from app model tables) |
| Retail names (from manuals) | URTM018 = Spacewalk 1, URTM022 = SP1 Lite, URTM023 = Strol 1E, URTM026 = SpaceWalk E4W, URTM028 = SpaceWalk E3 (manual incline). URTM026 and URTM028 are not named in app 3.6.22 |
| Chipset | Unknown |
| Radio | BLE GATT |
| FCC ID | Grantee Shenzhen Yile Dynamic Technology (2A8UT). Pads: 2A8UT-URTM018, 2A8UT-URTM01801 (SP1), 2A8UT-URTM028. 2A8UT-URTM023 and 2A8UT-URRCS02 cover the 433.92 MHz remote, which is not BLE |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` — scan, connect, command |
| Setup AP / advertised name | Require `URTM*` / `SYWP*`; never select on `0x1826` / `0xFFF0` alone |
| Passphrase protection | not_applicable (no pairing/auth found in treadmill classes) |
| Confidence | medium (static analysis only — no hardware capture yet) |

**Factory reset**: nothing recoverable from the app binary for treadmills
(the massager classes have a factory-settings command; treadmills don't).
The pads hold no network credentials or bonds, so there is nothing to
clear for local control.

**Rebinding**: any client may connect once the previous central
disconnects (single-connection peripheral, as typical for the class;
unconfirmed on UREVO hardware).

## Protocol Summary

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `0x1826` | Fitness Machine Service | FTMS models; standard characteristics below |
| `0xFFF0` | Proprietary frame service | UR treadmills (`URTM*`/`SYWP*`); write `0xFFF2`, notify `0xFFF1` |
| `0xFEE0` | OTA / version channel | UR treadmills except URTM018; write `0xFEE2`, notify `0xFEE1` |
| `0x180A` | Device Information | Model/serial/firmware strings `0x2A23`–`0x2A29` |

FTMS characteristic set (confirmed by the FTMS handler's UUID accessors in
app version 3.6.22): write `0x2AD9` (Control Point), notify `0x2ACD`
(Treadmill Data), `0x2ADA` (Fitness Machine Status), `0x2AD3` (Training
Status); read `0x2AD4` (Supported Speed Range), `0x2AD5` (Supported
Inclination Range). No vendor pre-amble or private characteristic exists
in this path. The app builds FTMS frames in code; assume the standard
FTMS 1.0 opcode set (`00` Request Control, `02` Set Target Speed as
uint16-LE 0.01 km/h, `07` Start/Resume, `08` Stop/Pause) until an HCI
snoop confirms what it actually emits.

### Frame-A grammar (UR class)

Both directions, recovered from the app's Frame-A builder, response dispatcher
and checksum routine:

```
02 <cmd> <sub> <payload...> <checksum> 03
checksum = (cmd + sub + sum(payload)) & 0xFF ^ 0x5A
```

`cmd` is the command class (`0x53` UR treadmill, `0x50` config query,
`0x51` status query, `0x40` light and switch configuration); `sub` is the action within the
class and is omitted on the `0x51` status query. The response dispatcher
requires `first == 0x02 && last == 0x03`.

A second family, Frame B, carries version/OTA traffic on `0xFEE0`. Its builder, serializer,
parser and CRC routine establish:

```
5A A5 <f1> <f2> <f3> <cmd> <sub> <len u16-LE> <data…> <crc u16-LE>
crc = CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, MSB-first, no final XOR)
      over all preceding bytes including the 5A A5 header, appended little-endian
```

`f1`–`f3` are three 1-byte header fields (`01 03 00` in the version query;
semantics unidentified). `len` is the uint16-LE data byte count. The
inbound parser rejects frames shorter than 11 bytes or with a bad CRC.

### Commands (write to `0xFFF2`, except the version query)

All bytes recovered by disassembling the app's command builders in version
3.6.22; checksums shown resolved. **None of these have been sent to real
hardware yet.**

| Command | Bytes | Verification |
|---------|-------|--------------|
| UR: start | `02 53 01 00 00 00 00 00 00 00 00 0E 03`, or with targets `02 53 01 <kcal> <time> <distance> <steps> <chk> 03` (four u16-LE values) | reported (static) |
| UR: set speed + slope | `02 53 02 <speed> <slope> <chk> 03` | reported (static) |
| UR: training stop | `02 53 03 0C 03` | reported (static) |
| UR: resume after pause | `02 53 09 06 03` | reported (static) |
| UR: training pause | `02 53 0A 07 03` | reported (static) |
| UR: get speed config | `02 50 02 08 03` | reported (static) |
| UR: get slope config | `02 50 03 09 03` | reported (static) |
| UR: get equipment status | `02 51 0B 03` (no sub byte) | reported (static) |
| UR: get switch config | `02 40 02 18 03` | reported (static) |
| UR except URTM018: get controller version (write to `0xFEE2`) | `5A A5 01 03 00 10 01 00 00 8C 6F` (Frame B) | reported (static) |

The start frame is the app's whole start: nothing else is sent to set the belt
going. Its four values are workout targets, and 0 means no target, which is
what the app's plain start sends. The fourth is a step count; earlier versions
of this page called it a workout mode and said the command could not be used.
Energy counts 0.1 kcal and distance 0.01 km, except that URTM018 gets the app's
values unscaled. The app divides the time by 60 for URTM018 and not for other
models, which suggests minutes on URTM018 and seconds elsewhere. An earlier
version of this page listed a start frame with no payload; the app never sends
that.

Speed and slope are one byte each, in tenths. **The speed is in whichever unit
the pad is set to.** The app sends the number it displays without converting
it, so `1E` is 3.0 km/h on one pad and 3.0 mph (4.8 km/h) on another. The app's
fallback range is 1.0 to 6.0 for a km/h pad and 0.6 to 4.0 for a mph one. The
spec's speed control carries no unit and stays within 1.0 to 4.0, which is
inside both.

### Responses

Inbound Frame-A frames arrive on the notify characteristic `0xFFF1`.
The response dispatcher keys on the protocol handler plus command/subcommand;
treadmill answers carry the same command class as the request. Recovered map:

| Key | Meaning |
|-----|---------|
| `51` (no sub) | Status report: state, speed, slope, time, distance, energy, steps |
| `53 01` | Start (prepare) acknowledgement |
| `53 02` | Speed/slope acknowledgement |
| `53 03` | Stop acknowledgement |
| `53 04` | BLE-link state |
| `53 09` | Resume acknowledgement |
| `53 0A` | Pause acknowledgement |
| `50 00` | Version information |
| `50 02` | Speed range: fastest, then slowest, in tenths |
| `50 03` | Slope configuration |
| `50 04` | Mileage / odometer |
| `53 10` / `53 11` | Dot-matrix screen contents / write acknowledgement (not URTM018) |
| `40 00` / `40 01` | Set-light acknowledgement / light report |
| `40 02` / `40 03` | Switch configuration / set-switch acknowledgement |
| `10 01` (Frame B) | OTA major version (not URTM018); expected on `0xFEE1`, not yet observed |

The app's two UR handlers (URTM018, and every other model) share response parsers. Keys `50 00`, `50 04`,
`53 04` and the dot-matrix pair have no matching builders in the UR handler —
treat them as response-only until a sender is confirmed on hardware. Command
class `0x40` is the treadmill's light and switch configuration (auto-pause,
half-screen, light, sound, unit), not a separate lighting product as this page
used to say. The payloads for setting them are not recovered.
The status and speed-range layouts come from the app's parsers and are in the
spec's service notes; the other answers still need an HCI snoop or further
parser analysis.

## Safety

Motorised exercise equipment with no authentication on the BLE link: once
the command bytes above are confirmed, anyone in radio range can start the
belt or change its speed. Treat the static-analysis command set as
unproven until exercised on hardware; verify the stop command first.

## Cloud dependency

None for control: the GATT endpoints are constants in the app. Account,
history sync and OTA are cloud-only features. App-side cloud surface seen
in the binary (the pad itself contacts none of it):

- API hosts: `https://service.urevosports.com`, `https://urevo.urevosports.com`;
  H5 pages on `https://h5.urevosports.com`
- Two hardcoded plain-HTTP IP endpoints: `http://106.52.219.41:8082`,
  `http://81.71.103.167` (likely legacy/fallback API hosts)
- OTA metadata: `/product/api/ota/otaCheckVersion`, plus product-metadata
  and connection/update-logging calls; history sync under `/data/api/…`;
  scale API under `/api/service-scale/…`

## App Provenance

| App | Package | Version | Source | SHA-256 |
|-----|---------|---------|--------|---------|
| UREVO | `com.urevo.app` | 3.6.22 (26042201) | APK | `3b39a90854c463f7b8cff7bf0a95562aba401c71c5a43e08287aec28d5f56f17` |
| UREVO | `com.urevo.app` | 3.6.22 | XAPK (bundle; 32-bit ARM Dart snapshot analysed) | `c446b0200ffb27e7bed720293dab5ad4bbe79d9008635673b363239821a4ab63` |

The store listed version 4.2.0 (2026-09-20) later; it has not been analysed.

Flutter app with its BLE stack in a Dart AOT snapshot. Analysis method:
Dart 3.4.3 cluster snapshot parse + ARM disassembly of the protocol functions
(custom tooling; jadx for the Java/manifest layer).

## Tools Used

- [x] APK/XAPK string analysis + jadx (Java layer, manifest)
- [x] Dart AOT snapshot parse + targeted ARM disassembly (frame grammar, checksum, command bytes, UUID accessors, response dispatch table, Frame-B layout + CRC)
- [ ] HCI snoop on hardware (needed for: confirming the UR endpoints, FTMS opcode set actually emitted, the remaining response field offsets, which value of the unit flag means mph)

## References

- [UREVO official site](https://www.urevosports.com/) — manufacturer status (active, 2026)
- [UREVO app on Google Play](https://play.google.com/store/apps/details?id=com.urevo.app) — protocol source

## Contributors

- Spec derived from static analysis of `com.urevo.app` v3.6.22 (clean-room; no vendor assets copied), 2026-08-12
