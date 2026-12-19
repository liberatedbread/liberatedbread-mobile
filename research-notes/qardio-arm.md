# QardioArm (A100/A101) Smart Blood Pressure Monitor — Research Notes

## What it is
QardioArm is a Bluetooth LE upper-arm blood pressure monitor from Qardio, Inc.
(San Francisco). Sibling devices on the same app/platform: QardioBase / QardioBase 2
smart scale and QardioCore ECG patch.

## Why it's abandoned (dated sources)
- Qardio, Inc. went bankrupt; the official app vanished from the Apple App Store —
  reported 2024-09-23 ([Apple Support Community](https://discussions.apple.com/thread/255768352)).
- Qardio cloud servers went down 2025-04-29 and did not return, breaking the official
  app's sync ([Apple Support Community](https://discussions.apple.com/thread/256006237)).
- Long-form post-mortem: [technodabbler.com, 2026-05-19](https://www.technodabbler.com/what-happened-to-qardio-when-connected-health-devices-stop-working/).
- Android app `com.getqardio.android` returns 404 on Google Play (checked 2026-08-03).

## Local BLE feasibility — CONFIRMED, with working open-source clients
- **LibreArm** (iOS, GPL, [github.com/ptylr/LibreArm](https://github.com/ptylr/LibreArm),
  live on the App Store) connects directly to the cuff over BLE — "no Qardio cloud or
  accounts required". Author's writeup: [ptylr.com, 2025-09-28](https://ptylr.com/posts/2025-09-28-librearm-breathing-new-life-into-qardioarm-devices).
- **LibreArm_Android** port: [github.com/agreenbhm/LibreArm_Android](https://github.com/agreenbhm/LibreArm_Android).
- Protocol (from LibreArm `Core/BPClient.swift`, cross-confirmed by the app transport):
  - Standard Blood Pressure service `0x1810`, measurement char `0x2a35` (SIG-standard
    Blood Pressure Measurement format: systolic/diastolic/MAP as IEEE-11073 SFLOAT, pulse).
  - Vendor control characteristic `583cb5b3-875d-40ed-9098-c39eb0c1983d` (inside the
    0x1810 service): `f1 01` starts advanced/attended measurement, `f1 02` cancels.
  - Battery: standard `0x180f` / `0x2a19`.
  - Pairing/bonding is used; on pairing ATT errors (codes 0x05/0x08/0x0C/0x0F) the cuff
    needs a factory reset via the LED pinhole, then forget-and-reconnect.
  - Cuff emits partial readings while inflating; only save when sys+dia present.
- No cloud, account, or MITM needed at any stage — fully local. This is the gold-standard
  rescue scenario.

## APK provenance and model boundary
- **Package**: `com.getqardio.android` (delisted from Play; acquired from a third-party mirror)
- **Version / SHA-256**: 2.5.1 / `50681c026b9ef2987b14a82307804b03e6e9b31bf319d58a4ce40197bf5e5b95`
- The 2026-08 pass performed DEX string triage. A later 2026-11-26 audit read
  the dedicated QardioArm transport and a 2026-11-27 pass statically analysed
  the bundled A200 image; no vendor source or binary is committed here.
- A100/A101 evidence remains the standard BP service `0x1810`, measurement
  `0x2a35`, and vendor control `583cb5b3-875d-40ed-9098-c39eb0c1983d` with
  `f1 01` start / `f1 02` cancel. A200 commands, login rules and status frames
  are documented separately in `device-specs/devices/qardio-arm-2.yaml`.
- The concrete Nordic Secure DFU ZIP is **QardioArm 2/A200 1.26.11 only**.
  Shared DFU library presence is not evidence for A100/A101. No dedicated
  A100/A101 OTA path was established, which is not proof that none exists.

## What needs cloud (nothing for control)
- Official app synced history to Qardio cloud — dead; LibreArm writes to Apple Health /
  Google Fit locally instead.
- No A100/A101 OTA path was established. The only recovered app-bundled payload
  is A200 1.26.11 and is outside this note's model scope; firmware is not needed
  for the documented A100/A101 local measurement path.

## Safety
- safety_class: MEDIUM. Blood pressure readings inform medication decisions; device is a
  cleared medical monitor, but any third-party client must not alter readings or give
  diagnostic advice (LibreArm explicitly positioned itself as wellness logging to satisfy
  App Store review). Start is advanced/attended and cancel remains non-advanced.

## Open questions
- QardioBase 2 scale and QardioCore ECG share the app; QardioBase BLE protocol is in the
  APK but NOT yet community-RE'd (openScale has no QardioBase support). Separate RE target.
- The app scanner establishes exact `QardioARM` for the original family; live
  A100/A101 advertisement properties and any A101 difference still need capture.
- Whether A100/A101 exposes any DFU service or accepts any image remains unknown;
  the A200 Secure DFU finding does not answer it.
