# UREVO Walking Pads — Research Notes

## What it is
UREVO (UREVO WELLNESS US CO., LTD / urevo.com) sells a large range of
under-desk walking pads and 2-in-1 folding treadmills (SpaceWalk E3S/E4,
Strol 2E Pro, CyberPad, etc.). All "smart" models pair over BLE with the
**UREVO** app for control and workout tracking; pads also ship with a
physical remote. Vendor is active and launching new models (CyberPad,
2025-04; retail listings into 2026).

## Why it's at risk
- Not abandoned — a **cloud-at-risk / app-quality** case. The UREVO app sits
  at **2.7 stars (214 reviews, 50K+ downloads)** on Google Play as of
  2026-08-04, the classic pattern for vendor treadmill apps that users
  tolerate only because there is no alternative.
- App handles tracking/report sync; pads are also sold through
  Amazon/Walmart/Academy channels, so long-term app maintenance is not
  guaranteed. If the app is pulled, new owners lose speed programs and
  stats, though the IR remote keeps basic control.
- UREVO pads are KingSmith-adjacent in hardware class but there is no
  evidence they share the KingSmith WiLink/FTMS stack.

## Local BLE feasibility
- Confirmed BLE control path: retail listings and urevo.com state the app
  controls the treadmill "via Bluetooth" (Academy listing for E4S,
  2026-02-06; urevo.com app page).
- RESOLVED 2026-08-10 (refined 2026-08-12): frame grammar and command set
  recovered from the APK's Dart AOT snapshot — see urevo-walking-pad.yaml.
  The app routes pads to one of two treadmill protocols: standard FTMS
  (service 0x1826) and UREVO's own "UR" protocol. The advertised name is
  checked first, so URTM*/SYWP* always selects UR: service 0xFFF0, write
  0xFFF2, notify 0xFFF1, Frame-A frames with command class 0x53
  (prepare/stop/pause/resume/set-speed/config queries recovered). Every UR
  model except URTM018 also has an OTA channel, service 0xFEE0 (write
  0xFEE2, notify 0xFEE1), which carries the Frame-B (5A A5) version query.
- CORRECTED 2026-12-30: an earlier version of this note said the UR class has
  no UUID constants and that 0xFFF0 belonged to a third, "FT" treadmill class
  with command class 0x44. The UR endpoints are constants in the app, and
  class 0x44 is UREVO's exercise-bike protocol, so do not send it to a
  treadmill. None of this is confirmed on hardware. No pairing/auth on any
  control path.

## APK details
- **Package**: `com.urevo.app` ("UREVO")
- **Version**: 3.6.22 (versionCode 26042201), fetched 2026-08-04 via apkeep
  (APKPure XAPK)
- **XAPK SHA-256**: `c446b0200ffb27e7bed720293dab5ad4bbe79d9008635673b363239821a4ab63`
- Flutter app (correction: the earlier triage said "not Flutter" — wrong;
  UI/logic are Dart AOT in `config.armeabi_v7a.apk`'s compiled Dart library,
  Dart 3.4.3; the 7 DEX in the base APK are just the host + plugins, BLE
  via flutter_reactive_ble). Decompiled 2026-08-10 with a custom snapshot
  parser + capstone (workspace/static/urevo-walking-pad/analysis/).

## Open questions (updated 2026-08-10)
- BLE name prefix: `URTM*`/`SYWP*` match keys code-confirmed as prefixes
  (URTM022 = SP1 Lite per its manual).
- UR-class GATT endpoints: 0xFFF0 / 0xFFF2 / 0xFFF1 from the app's constants;
  still to be confirmed by a hardware capture. Whether pads advertise 0xFFF0
  is unknown.
- FTMS vs custom: both exist. URTM*/SYWP* names always use UR; 0x1826
  selects FTMS only for other names, which are unknown.
- Pairing token / handshake: none on the control path. Resolved.
- Stats sync: app-side + cloud; local control never touches the cloud.
- Remaining for one HCI snoop: speed scale factor (whole km/h vs 0.1 km/h),
  prepare-command mode values and distance unit, u16 endianness in status
  frames.

## Sources
- Play Store search result: UREVO app 2.7★, UREVO WELLNESS US CO., LTD (2026-08-04)
- urevo.com/pages/urevo-app and product pages (active 2025–2026)
- Academy E4S listing: "control your treadmills via Bluetooth" (2026-02-06)
- qdomyos-zwift src/devices listing (no UREVO driver; checked 2026-08-04)
