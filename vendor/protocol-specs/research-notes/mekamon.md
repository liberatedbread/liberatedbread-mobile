# MekaMon (Reach Robotics) — Research Notes

## What it is
**MekaMon** (Berserker V1 2016 / V2 2017): four-legged app-controlled battle robot with augmented-reality gameplay, from UK startup **Reach Robotics**. Phone↔robot link is **BLE**; the Unity-based app adds AR overlays and a visual-programming mode.

## Why it is abandoned
- Reach Robotics **shut down in Sept 2019** (founder Silas Adekunle's announcement; widely covered, e.g. The Robot Report/TechCrunch 2019-09). "The consumer robotics space is an inherently challenging market."
- Apps pulled from app stores; company dissolved. Note: the github.com/Reach-Robotics org still online is a **different** Australian company (subsea manipulators) — do not confuse.
- The robot is a brick without BLE control; no cloud account was ever required for basic drive, but the dead app is the only shipped controller.

## Local BLE feasibility: GOOD (proven, protocol published)
- No cloud dependency in the control path — BLE GATT direct to the robot.
- Prior art: [Hackaday 2021-11-03, "Hacking The Mekamon Robot To Add New Capabilities"](https://hackaday.com/2021/11/03/hacking-the-mekamon-robot-to-add-new-capabilities/) → [hackaday.io project 159212](https://hackaday.io/project/159212/instructions): Raspberry Pi talks to the robot over BLE and drives it autonomously (custom camera head). Confirms the BLE channel is unauthenticated and scriptable.
- More prior art, found 2026-12-27 (reported, not tested here):
  - [dzik32/Mekamon-BLE-Project](https://github.com/dzik32/Mekamon-BLE-Project) (MIT, last change 2026-06-15): Python library and desktop app, with a [protocol document](https://github.com/dzik32/Mekamon-BLE-Project/blob/main/MEKAMON_PROTOCOL.md).
  - [yabbas/mekamon](https://github.com/yabbas/mekamon) (Python, no licence file, last change 2026-12-27): a second, more detailed [protocol document](https://github.com/yabbas/mekamon/blob/main/PROTOCOL.md) that marks what was tried on a real robot with firmware 1.10 and 2.13.
  - [deltanetworks404/MekaMon-Remote](https://github.com/deltanetworks404/MekaMon-Remote) (Android, no licence file, last change 2026-11-25): a touch controller with an APK.
  - [zredlined/control-my-mekamon](https://github.com/zredlined/control-my-mekamon) (Python, MIT, last change 2019-05-06): the earliest API found.
- Both protocol documents agree on the link and the framing. The link is the Nordic UART service (`6e400001-b5a3-f393-e0a9-e50e24dcca9e`, write `6e400002-...`, notify `6e400003-...`). A frame is the COBS-encoded message, one checksum byte (sum of the encoded bytes, modulo 255, plus 1) and `00`.
- From yabbas: the app accepts names that contain `MEKA_`, and firmware 1.10 rejected direct joint control and the head light commands that 2.13 accepts.
- Both documents list firmware-update messages. Leave those alone: they can brick the robot.
- Static triage of `com.reachrobotics.mekamon` v2.3.0 (Unity app, 169 MB XAPK): no GATT UUIDs surfaced in a cheap string sweep — the BLE layer is a Unity plugin/native lib; needs either jadx on the plugin or one nRF Connect scan + HCI snoop. Strings confirm VisProg block system and `mekaId` identifiers.

## APK provenance
- **Package**: `com.reachrobotics.mekamon` ("MekaMon"), version **2.3.0** (versionCode 54) — final.
- **Source**: apkeep `-d apk-pure` (XAPK, 168.9 MB; APK Info says "XAPKOBB").
- **SHA-256 (XAPK)**: `5b96ff7f0a745cc2668d2e7853c57a5e1364c43c5b2bd793983c207ca46a943f`
- APKPure history 1.0.1 → 2.3.0.

## What needs cloud
- Nothing confirmed for basic control; AR battle content/leaderboards presumably had server bits, all dead.

## Open questions
1. Which commands each firmware version accepts (V1 vs V2 hardware may differ too).
2. Infrared "weapon" fire and hit on a real robot.

## Verdict
Easy to medium: company dead, and the UUIDs, framing and commands are published by two independent projects. The next step is a spec built from both documents, then checked on a robot. APK is safely mirrored.
