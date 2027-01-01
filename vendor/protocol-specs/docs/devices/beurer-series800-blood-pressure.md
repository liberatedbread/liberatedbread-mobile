# Beurer Premium 800 (BM92) Blood Pressure Monitor

> **Status**: Research
> **Protocol**: BLE
> **Manufacturer**: Beurer GmbH
> **Manufacturer Status**: Active (vendor in business; cloud strictly optional)

## Overview

The Beurer "Premium 800", model **BM92**, is an
upper-arm Bluetooth blood-pressure monitor with voice output, a 2-user ×
120-reading memory, WHO risk classification, and cuff-position and arrhythmia
indicators. It belongs to Beurer's HealthManager family and pairs with the
"beurer HealthManager Pro" app (`com.beurer.healthmanager`).

!!! note "Looking for the Series 800?"
    The US "Series 800" is the **BM69W**: see [Beurer BM69](beurer-bm69-blood-pressure.md).
    This page once used that name for the BM92, and its address still does.

!!! warning "Medical device"
    Readings synced through this spec are a personal log, not a clinical
    measurement, and must never be the sole basis for a medication decision
    or for deciding whether to seek care. Chart them if you like; dose from
    the monitor's own display and your care team's instructions. The spec
    carries a `safety_advisory` saying so.

The good news up front: the BM92 implements the **standard Bluetooth SIG Blood
Pressure Profile**, so there is no proprietary command protocol to liberate —
any generic BLE BP-profile client can read it, and the vendor cloud is optional
account sync, not a dependency.

!!! warning "Corrected: the byte order"
    Earlier versions of this spec said Beurer sends every pressure big-endian.
    That was wrong. The record is little-endian, as the standard says. Only the
    pulse is swapped, and only on the BM85 and BM59 family. A client built from
    the old version reads a BM92 wrongly. The status byte is at 17, not 18.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | BM92 (US "Premium 800"); wrist sister BC54W advertises as `PREMIUM800W` |
| Category / hierarchy | `health` + `["measurement", "health", "blood_pressure"]` |
| Manufacturer | Beurer GmbH |
| Companion app | beurer HealthManager Pro (`com.beurer.healthmanager`); no account required for local use |
| Chipset | Unknown (no teardown/FCC detail retrieved) |
| Radio | BLE only — no WiFi |
| FCC ID | Unknown — device.report lists a filing dated 2023-08-30 but is bot-blocked, and the 2023 US manual prints none; needs a device-label photo |
| BLE name | `PREMIUM800` |

## Initial Setup

Nothing to provision or register. Enable Bluetooth in the monitor settings,
select the user memory before inflation, and connect when the monitor
transfers the saved result.

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Advertised name | `PREMIUM800` (BM92), `PREMIUM800W` (BC54W) |
| Passphrase protection | not_applicable (no WiFi, no app-level PIN; the OS may ask for a passkey) |
| Confidence | medium (app analysis and vendor manual; not replayed against hardware) |

The app does not ask for a bond itself and carries no PIN. Beurer's manuals for
sibling monitors (BM 96, BM 54) have the monitor show a PIN at first connection,
entered on the phone, so a passkey prompt is possible. Unconfirmed for the BM92:
its own manual mentions no PIN, passkey or pairing code.

The BM92-specific manual workflow is:

1. With the monitor switched on, hold **MEMORY** to enter settings. The 2023
   US manual says **three seconds**; the Pro 1.17.2 tutorial says **five
   seconds**. Follow the prompt for the actual device/app version rather
   than generalizing either hold time.
2. Advance through the settings until the Bluetooth icon flashes, select
   **On** with the arrow buttons, and confirm with **START/STOP**. Set a
   valid date/time before taking offline measurements.
3. Select user memory **1** or **2** with the User button, then inflate the
   cuff and take a measurement. The result saves automatically.
4. With HealthManager Pro or another BLE client ready, connect when
   the monitor advertises for its automatic transfer. Do not power it off
   during transfer. `Er7` on the display means the data could not be sent:
   enable Bluetooth on the phone and start the app. The monitor switches
   itself off after one minute without a button press.
5. Enable **indications** on `0x2A35` (CCCD write of `0x0002`) and collect
   saved records, parsing them per the format below.

This is **post-measurement saved-record transfer**, not app-controlled cuff
inflation or continuous live-pressure streaming. The manual does not establish
that merely powering on an already-paired monitor exports every missed
record; use the Pro reconnect/transfer prompt or take a new measurement until
a capture establishes other behavior. Measurements still work without the
phone and remain in the two 120-entry user memories.

**Factory reset** (from the 2023 US manual; not verified on hardware): with the
monitor on, press **MEMORY** (`AVG` flashes), press an arrow button to reach
the morning average, then hold **both arrow buttons for 15 seconds** until `CL`
appears. This erases every saved reading and restores the default settings. The
manual does not say whether Bluetooth bonds are cleared.

**Clearing one user's readings**: with the monitor on and that user selected,
press **MEMORY**, then hold both arrow buttons for **5 seconds** until `CL 0_`
appears.

**Rebinding to a new phone**: just pair from the new phone. There is no network
credential to move. If the device stops accepting new bonds, remove the
OS-level bond on the old phone first (a common single-bond peripheral symptom,
not yet confirmed on this device).

## Protocol Summary

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `0x1810` | Blood Pressure | Standard SIG service; the entire measurement surface |
| `0x180A` | Device Information | Model `0x2A24`, firmware `0x2A26`, hardware `0x2A27` |
| `0x180F` | Battery | Standard level `0x2A19` (0–100 %) |

Characteristics of interest:

| UUID | Name | Properties | Notes |
|------|------|-----------|-------|
| `0x2A35` | Blood Pressure Measurement | indicate | Record stream; enable via CCCD |
| `0x2A49` | Blood Pressure Feature | read | Listed for the family; **presence on BM92 unverified** |

### Record format (`0x2A35` indication payload)

The standard record, little-endian. The offsets are the fixed ones the vendor app
reads; they hold when flags bits 1 to 4 are all set.

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 1 | Flags: bit0 = kPa (multiply by 7.50061683 for mmHg); bit1 time, bit2 pulse, bit3 user, bit4 status present |
| 1–2 | 2 | Systolic, SFLOAT |
| 3–4 | 2 | Diastolic, SFLOAT |
| 5–6 | 2 | Mean arterial pressure, SFLOAT |
| 7–8 | 2 | Year, uint16 |
| 9–13 | 5 | Month, day, hour, minute, second |
| 14–15 | 2 | Pulse, SFLOAT |
| 16 | 1 | User slot (which of the 2 memories) |
| 17–18 | 2 | Status: bit2 (0x04) = irregular heartbeat |

This comes from the app's decoder. No BM92 record has been captured.

### Commands

None. The vendor app writes a clock to some models (BM59, BM48, Elite 900) but
not this one, so set the date and time on the monitor. The app also runs a
[Current Time server on the phone](beurer-bm69-blood-pressure.md#which-way-round);
whether the BM92 uses it is unknown.

No OTA path exists for the BM92 in either
app (firmware update support exists only for the BF880/BF980/BF990 WiFi
scales).

## Cloud Dependency & Keep-Alive (Home Assistant)

**The device does not depend on the cloud at all.** It has no WiFi and never
phones home; all measurement transfer is local BLE. The Beurer cloud
(`hmpro.connect.beurer.com` EU / `hmpro-us.connect.beurer.com` US, plus SSO
and classic-sync hosts — all alive and responding as of 2026-08-18, with
Beurer actively shipping product) only provides optional account sync/backup
in the app, which itself works fully without registration.

Practical guidance:

- Use a BLE Blood Pressure Profile client with the record format above. In
  Home Assistant, an ESPHome Bluetooth proxy plus a parser for the SFLOATs and
  kPa flag is the likely route, but this spec remains untested on
  a BM92 and has no dedicated HA integration yet.
- Blocking or DNS-redirecting `hmpro*.connect.beurer.com` and
  `sync.connect-beurer.com` does not impair local BLE operation, if you want
  the vendor app but not its telemetry.
- smurfix/ble-stuff demonstrates fully cloud-free sync of the sister BM85
  over the identical `0x1810`/`0x2A35` path — supporting evidence for local
  access, not a substitute for a BM92 capture.

## Tools Used

- [x] Static analysis of both vendor apps (Pro 1.17.2 and 1.22.0, classic 2.17)
- [x] Live HTTPS probes of the cloud endpoints (2026-08-18)
- [x] US BM92 manual and Pro workflow review (2026-11-07)
- [ ] No BM92 packet capture yet — bonding type, 0x2A49 presence, exact
      record tail, and history-transfer behavior still need hardware

## References

- [Official Beurer BM92 / Premium 800 instructions (2023 US edition)](https://www.shop-beurer.com/cdn/shop/files/101.55_BM92_2023-04-04_01_IM_BEU-USA.pdf?v=17104474228358017001) — Bluetooth setup, user selection before measurement, automatic saved-result transfer and troubleshooting
- [Beurer Premium 800 product page](https://www.shop-beurer.com/products/copy-of-beurer-blood-pressure-arm-monitor-auto-400)
- [beurer HealthManager Pro (Google Play)](https://play.google.com/store/apps/details?id=com.beurer.healthmanager)
- [beurer HealthManager classic (Google Play)](https://play.google.com/store/apps/details?id=com.beurer.connect.healthmanager)
- [smurfix/ble-stuff — BM85 local reader](https://github.com/smurfix/ble-stuff)
- [openScale issue #111 — Beurer scale protocol notes](https://github.com/oliexdev/openScale/issues/111)
- [device.report BM92 page (FCC filing, bot-blocked)](https://device.report/beurer/bm92)
- [Bluetooth SIG Blood Pressure Profile](https://www.bluetooth.com/specifications/specs/blood-pressure-profile-1-1-1/)

## Contributors

- research/acquisition agent — app acquisition, decompile, protocol recovery (2026-08)
