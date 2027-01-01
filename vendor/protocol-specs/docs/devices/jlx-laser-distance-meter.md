# Johnson JLX LDM330 / LDM130 Laser Distance Meter

> **Status**: Verified and manually confirmed on LDM330; LDM130 remains untested
> **Protocol**: BLE
> **Manufacturer**: Johnson Level & Tool (Precaster Enterprises OEM platform)
> **Manufacturer Status**: Active

## Overview

The Johnson JLX LDM330 (model 40-6013) is a 330 ft Bluetooth laser distance
meter with an integrated angle sensor; the LDM130 is its 130 ft sibling. Both
pair with Johnson's "Measure-Up" app (Android package `com.winho.measure_up`).
The OEM behind the "winho" package root is Precaster Enterprises Co., Ltd.
(Taichung, Taiwan): the same app codebase also builds Precaster's own iM2 app
plus sibling-branded apps (Starrett STR3, Ronix, MeasureMate,
MeasureCam/TargetCam variants), so the protocol below covers a family of
rebadged meters. Four sibling APKs (iM2, Measure Mate, RonixMeasureBox,
RonixTargetCam) were acquired and confirmed at the binary level to carry the
same `f151`/`f154` UUIDs and frame literals. Two later apps published under
Precaster's own package names, `com.precaster.measuremate` 1.1 (native) and
`com.precaster.measurematev3` 1.1.0 (Flutter), carry the same UUIDs, command
bytes and frame literals by static analysis; neither has been recorded against
a meter.

The protocol was recovered from Measure-Up, then verified against a live
LDM330 and a vendor-app capture: advertised identity, `f150`/`f151`/`f154`,
init, keep-alives and measurement frames were all observed. A maintainer
manually confirmed the normal LDM330 measurement flow again on 2026-11-08.
It is minimally verified rather than complete: LDM130 has not been tested,
the remote `m` command works only while the display is awake, and stock BlueZ
cannot finish enumeration because of the separate `0x2b3a` stall described
below.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | LDM330 (40-6013); sibling LDM130 |
| BLE module | Precaster `BT A8105`; hardware `A810501`, firmware `0001`, software `1000` |
| Radio | BLE (GATT server), AMICCOM silicon (Bluetooth company id `0x00C0`), public address and advertised `f150` service |
| FCC ID | Not found |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `Laser Distance Meter` with service `0000f150-0000-1000-8000-00805f9b34fb`; Measure-Up scans unfiltered, while the Precaster-published MeasureMate apps filter on the name alone (native) or on the name or `f150` (Flutter) |
| Passphrase protection | not_applicable |
| Confidence | high for LDM330 (live + capture); low for LDM130 |

**Factory reset**: none exists or is needed. The meter holds no bonds,
credentials, or client state — the app connects without pairing. Removing the
batteries (2×AAA) is the only reset relevant to a BLE client.

**Rebinding to a new network**: not applicable (no Wi-Fi). Any client can
connect at any time; when the meter powers its radio down it sends a
`Zbleoff` notification first, and the vendor app simply reconnects.

To enable Bluetooth on the meter, press and hold its Bluetooth button (per
the vendor quick-start guide), then select the meter from the app's scan list.

## Protocol Summary

### BLE Services

| UUID | Role |
|------|------|
| `0000f150-0000-1000-8000-00805f9b34fb` | Confirmed primary LDM service; advertised and enumerated |
| `0000f151-0000-1000-8000-00805f9b34fb` | command_rx (write/write-without-response): init, keep-alive, measure |
| `0000f154-0000-1000-8000-00805f9b34fb` | data_tx (notify): handshake and measurement frames |
| `0000fff3-0000-1000-8000-00805f9b34fb` | Secondary vendor service with `fff4` notify and `fff5` write/write-without-response; role and payload unknown, do not use |
| `00001800-0000-1000-8000-00805f9b34fb` | Generic Access (`2a00`, `2a01`, `2a04`), read |
| `00001802-0000-1000-8000-00805f9b34fb` | Immediate Alert (`2a06`) |
| `00001803-0000-1000-8000-00805f9b34fb` | Link Loss (`2a06`) |
| `00001804-0000-1000-8000-00805f9b34fb` | Tx Power (`2a07`) |
| `0000180d-0000-1000-8000-00805f9b34fb` | Stock Heart Rate service (`2a37`/`2a38`); no measurements observed, not a distance channel |
| `0000180f-0000-1000-8000-00805f9b34fb` | Battery Level (`2a19`), read/notify |
| `0000180a-0000-1000-8000-00805f9b34fb` | Device Information identifying the Precaster module |

A 2026-11-07 independent GATT report confirms the `fff3` pair and standard
services, with `responses: []`: those are property observations, not command
or response evidence. Do not send the f150 init/measure frames or another
product's protocol to `fff3`.

### Commands

#### Command: init

**Request** (write to `f151`, 6 bytes, fixed):

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 6 | `03 0D 0A 03 0D 0A` — sent when subscribing, and in reply to `Ztest01`; before or after the CCCD write both worked |

#### Command: measure

**Request** (write to `f151`, 13 bytes):

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 1 | `0x23` (`#`) header |
| 1 | 1 | `0x0A` (LF) header |
| 2 | 1 | ASCII command `'m'` |
| 3 | 9 | NUL padding |
| 12 | 1 | Checksum `0x9A` = 8-bit sum of bytes 0–11 |

Full bytes: `23 0A 6D 00 00 00 00 00 00 00 00 00 9A`

#### Command: link keep-alive

Answer to the device's `Ztest02` notification (write to `f151`, 13 bytes):
`23 0A 4C 69 6E 6B 00 00 00 00 00 00 BB` — `'#' LF "Link"`, NUL-padded,
checksum `0xBB`.

Note: the MeasureMate and Ronix builds carry a dead, unreferenced second copy
of the BLE service class that writes the same payload with checksum `0xDB`. Do
not send it: it is not the sum of the frame, that copy also misspells the
`Ztest02` literal, and `0xBB` held a live session.

`Ztest02` arrives roughly every 5 s, and up to 8.5 s apart when a measurement
falls in between. Answer each one: a session that did stayed up for three
minutes, and one that did not got `Zbleoff` after 43.7 s.

### What the YAML drives, and what it cannot

A spec-driven client can subscribe to `f154`, send init, show each reading with
its display unit, trigger a measurement and answer `Ztest02` (`keep_alive`)
from the spec alone. A client that does not read `keep_alive` should expect the
meter to close the session after about 44 s. The spec picks out readings by the decimal point at byte 3;
a reading of 100 m or more may not have it there, and has not been captured.

### Notifications (device → app, `f154`, 10-byte ASCII, NUL-padded)

| Frame | Meaning |
|-------|---------|
| `Ztest01` | Handshake request → client writes the init frame |
| `Ztest02` | Keep-alive request → client writes the link frame |
| `Zbleoff` | Meter is powering its BLE radio down; treat as clean disconnect |
| `error1`…`error6` | (Hypothesis) measurement failure codes; the app compares against these strings but never produces them — and a literal `errorN` frame actually crashes the app's `Float.parseFloat` (uncaught `NumberFormatException`), so this build silently drops error frames before the comparison runs |
| other | Measurement frame, see below |

**Measurement frame**:

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 1 | Prefix character; the vendor app discards it (meaning unknown; `A`, `B` and `C` seen on plain readings) |
| 1 | 6 | Fixed-width ASCII decimal value, always **meters** (e.g. `02.509`) |
| 7 | 1 | Unit code = device display setting: `a`=m, `b`=ft, `c`=in, `d`=ft'in" 1/32, `e`=in 1/32, `f`=in 1/16, `g`=in 1/8, `h`=in 1/4, `i`=in 1/2, `j`=Taiwanese/Chinese foot |
| 8 | 2 | NUL padding |

A captured example is `A02.509b`: 2.509 m, with the meter's display in feet.
The LDM330 manual lists only the units behind codes `a` to `g`; `h`, `i` and
`j` come from the app.

The value is meters regardless of the unit code; the app converts for display.
A unit code outside `a`–`j` hits the app's `default:` branch and is surfaced
to the UI as `Zbleoff` — treat unknown unit codes as unknown, not as a
power-down. The LDM330's angle sensor does not appear in the recovered BLE
code of any acquired build (Measure-Up, iM2, MeasureMate, Ronix) — every
frame carries a single scalar distance, so angle is likely on-device only
(unverified).

## Linux desktop sees zero services

A BlueZ-based client — `bleak`, `flutter_blue_plus` on Linux, anything layered
on `bluetoothd` — connects to this meter, negotiates an MTU, and then discovers
**no services at all**. That is this device, not your code.

On a first connection, right after the MTU exchange, `bluetoothd` sends a Read
By Type for Server Supported Features (`0x2b3a`) and queues primary discovery
behind it (`src/shared/gatt-client.c`, unchanged from BlueZ 5.66 through master;
reproduced on 5.72 and 5.85). The meter answers that read with silence rather
than an error, so `bluetoothd` waits out the 30 s ATT transaction timeout,
abandons init, and reports the device "resolved" with an empty database — about
32.5 s in, with the ATT channel left dead. A client that gives up sooner (the
app retries discovery for ~6 s) just sees the empty result earlier; waiting
longer does not help, because the database is still empty when `bluetoothd`
finally answers. (An earlier version of this page blamed the Database Hash,
`0x2b2a`; `bluetoothd` reads that before discovery only when a cached database
already contains one, never on a first contact.)

What still works: plain Read Requests **by handle** (every Device Information
string and the battery level read fine), Exchange MTU, and — over a raw ATT
channel — discovery, writes and notifications. Android and iOS are unaffected.

Narrower than it first looked. In the vendor-app HCI capture the meter answered
every Read By Type it received (29 by-type and 9 by-group-type requests, 38
responses, no silences), but nearly all of those asked for GATT declarations.
The one by-type read of a value, Appearance (`0x2a01`), got `Attribute Not
Found` (`0x0a`) although the meter lists it at handle `0x0005`. So by-type
discovery works and by-type value reads do not; read values by handle. That
capture never contains a read of `0x2b3a`. Android skips
it for a peer like this one, which reports LL version `0x01` and no LE features.

**No `bluetoothd` setting fixes it.** `Cache = no` under `[GATT]` in
`/etc/bluetooth/main.conf` suppresses only the cached hash read, and no key
skips the `0x2b3a` read. What works on Linux is a client that owns the ATT fixed
channel (L2CAP CID 4) itself and never sends `0x2b3a`: `gatttool`, or an app
that opens the channel directly. The spec records this as
`device.host_compatibility` (`stack: bluez`, `status: incompatible`,
`workaround: raw_att`), so such a client can go direct from the first
connection. Otherwise, drive the meter from Android or iOS.

## Family survey (Bluetooth laser distance meters)

| Family | Transport | Notes |
|--------|-----------|-------|
| **Precaster Enterprises platform (this spec)** | BLE | Johnson LDM130/LDM330 (Measure-Up app), Precaster iM2, Starrett STR3, Ronix, MeasureMate, MeasureCam/TargetCam builds share one codebase (per the APK's internal list of brand builds; Ronix builds use the older `com.wiho` package root). ASCII frames over `f151`/`f154`. |
| Mileseey (P7/T7/R2B/M120/DT20-old, Suaoki rebadges) | BLE | Open protocol, transmits unit; supported by ImageMeter. Newer models (DT20-new, D5/D5T/D9 Pro, S50) moved to an encrypted protocol and are listed as unsupported by ImageMeter; D9 Pro rides the Tuya Smart Life app. |
| [Bosch GLM](bosch-glm-rangefinder.md) 50 C / 100 C / PLR 30-50 C | Bluetooth Classic SPP | Reverse engineered; see philipptrenz/BOSCH-GLM-rangefinder (pymtprotocol). Remote trigger supported. |
| [Bosch GLM](bosch-glm-rangefinder.md) xx-27 C generation | BLE | Newer closed BLE protocol (MeasureOn app); ImageMeter supports with manual protocol selection; partial RE in pklaus/bsch. The GLM 50-27 CG has its own spec here. |
| Leica DISTO ([D1/D110](leica-disto-d1.md), D2/X3/X4/D810…) | BLE | Leica publishes its DISTO BLE interface documentation; ImageMeter supports broadly (some models need "Unencrypted App Mode"). |
| CEM iLDM series | BLE (new) / Classic (old) | Open protocol, transmits unit + remote trigger; ImageMeter-supported. |

See the [ImageMeter supported-devices table](https://www.imagemeter.com/manual/bluetooth/devices/)
for the broadest cross-brand catalogue (70+ models, noting which transmit units
and which are encrypted/unsupported).

## Tools Used

- [x] apkeep (APK fetch from APKPure mirror) — `com.winho.measure_up` v1.0.1, sha256 `fc7ac7272f8604bc3636874055a4d6fe7f6b5e989ee02db1255ce9a9e9fd9deb`
- [x] apkcombo fetch of sibling builds (protocol family confirmed at the binary level):
  - `com.winho.im2` 3.0.0, sha256 `ee535b7b4e69d2922761d4cb08bb43e950a2d21c7ca1abdb1ce05b92c11ecd04`
  - `com.winho.measure_mate` 1.0.0, sha256 `ec7ec7e0f78871a6a8f5bc9b2651660539d4fd4e57cbb415e75786503da2bf61`
  - `com.winho.ronix_measure_box` 1.0.0, sha256 `dd08598668251bfdbcd46c9625ae0405a4d5d007f3379495dd5bb111521f2858`
  - `com.winho.ronix_target_cam` 1.0.0, sha256 `9f335cdb0970a24fe29a09e6161132825c1f8735b6c5e9d51398d52f89b69e06`
- [x] jadx / apktool static analysis (output under `workspace/static/jlx-laser-distance-meter/`, gitignored)
- [x] Live LDM330 sessions over a raw ATT channel and a vendor-app HCI capture — identity, GATT, keep-alives and measurements verified
- [x] Maintainer manual confirmation of the normal LDM330 measurement flow — 2026-11-08

## References

- [Johnson LDM330 product page](https://www.johnsonlevel.com/P/1762/LaserDistanceMeterwAngleSensorandBluetooth)
- [Precaster Enterprises (OEM)](https://www.precaster.com.tw/)
- [LDM330 Quick Start Guide (PDF)](https://www.johnsonlevel.com/Content/files/Manuals/LDM%20330%20Quick%20Start%20Guide.pdf)
- [Measure-Up APK listing (APKPure mirror)](https://apkpure.net/measure-up/com.winho.measure_up)
- [philipptrenz/BOSCH-GLM-rangefinder](https://github.com/philipptrenz/BOSCH-GLM-rangefinder)
- [pklaus/bsch (Bosch BLE RE)](https://github.com/pklaus/bsch)
- [EEVblog: Mileseey D9 Pro Bluetooth thread](https://www.eevblog.com/forum/projects/mileseey-d9-pro-laser-distance-measure-ideas-for-interfacing-via-bluetooth/)

## Contributors

- Kimi Code CLI agent - initial static-analysis recovery (desk research only)
