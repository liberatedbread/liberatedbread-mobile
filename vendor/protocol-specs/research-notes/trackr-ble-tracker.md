# TrackR (bravo / pixel) — Research Notes

Coin-sized BLE item trackers (CR1616/CR2016, buzzer + button) from TrackR, Inc. — founded as Phone Halo, rebranded to **Adero** in Dec 2018 ([VentureBeat, 2018-12-03](https://venturebeat.com/technology/adero-formerly-trackr-launches-new-smart-tag-system-with-proactive-notifications)), then shut down entirely.

## Why it's abandoned
- Company dead; app and cloud services discontinued **2021-08-15**: "TrackR will no longer be supported on Apple or Android devices after August 15, 2021" ([Geek News Central, 2021-09-22](https://geeknewscentral.com/2021/09/22/farewell-trackr/)). Corroborated by a [kimola report](https://kimola.com/reports/trackr-pixel-unveiling-the-impact-of-app-discontinuation-amazon-en-us-151109) (app discontinued, company shutdown 2021).
- App delisted from Play; mirrors still host it (Uptodown lists `com.phonehalo.itemtracker` up to 4.1.0, Jan 2020 upload).
- Crowd-GPS network is gone forever, but that was always cloud-side; the device-to-phone BLE link is the interesting part and is fully local.

## Local BLE feasibility: HIGH
- Static pass over the companion APK (DEX strings) shows TrackR uses **standard Bluetooth GATT profiles** — no custom crypto visible:
  - `0x1802` Immediate Alert / `0x2A06` Alert Level — the "ring my tracker" feature. Writing 0x01/0x02 to 2A06 should ring any TrackR from any BLE host, no app, no pairing keys (typical for DA14580-class trackers; confirmed-in-app strings: "Immediate alarm START/STOP request received").
  - `0x1803` Link Loss — separation alerts.
  - `0x180F` Battery / `0x2A19`; `0x180A` Device Info / `0x2A26` firmware rev; `0x2A05` Service Changed.
- Hardware prior art: [TrackR Bravo teardown (diystuff.nl, 2024-07)](https://diystuff.nl/embedded/trackr-bravo-teardown/) — PCB/component analysis.
- Two open-source clients exist (see Prior art).
- TrackR also worked as a "find your phone" button (press tracker → phone rings); the button-to-host path is likely a notify on a custom characteristic or HID — NOT yet identified. Open question.

## Prior art (found 2026-12-27)
- [kennethchoe/trackr-finder](https://github.com/kennethchoe/trackr-finder) (Android, MIT, last change 2026-11-15): rings a **TrackR pixel**, reads its battery and warns when it is left behind. Its author reports all three verified, on one phone.
- [danielweidman/TrackR-Web-Bluetooth-API](https://github.com/danielweidman/TrackR-Web-Bluetooth-API) (Web Bluetooth, no licence file, last change 2022-05-25): the earlier proof of concept for ringing.
- Both ring it by writing the standard alert level to `2A06`, which matches the static pass above. The first uses `0x01` or `0x02` to ring and `0x00` to stop, and needs no pairing or bonding.
- The pixel advertises with a name that starts `tkr`.
- Neither reads the tracker's own button.

## APK details
- **Package**: `com.phonehalo.itemtracker`
- **Source**: apkeep, apk-pure (2026-08-03) — downloaded OK
- **SHA-256**: `f3d67324150f1d89dcb57197a654586d812663ba5ef6b964818c6b565b4960ee` (62,885,521 bytes)
- Version: latest available on APKPure (Uptodown shows 4.1.0 as final, Jan 2020); multidex, Kotlin, Mapbox native libs (crowd-GPS maps), Crashlytics. BLE code lives in two dedicated internal packages (a BLE service and an item-alert manager).
- Triage done via DEX `strings` only — full jadx not needed for the UUID set.

## Open questions
- Which characteristic carries the tracker's button-press event (reverse ring)?
- Whether newer Adero-era tags use the same GATT (Adero "smart tags" were a different, org-based system — likely out of scope).
- Whether the bravo also advertises as `tkr` (reported for the pixel only).
- Battery: bravo = CR1616, pixel = CR2016 (verify per model).

## Sources
- https://geeknewscentral.com/2021/09/22/farewell-trackr/ (shutdown, 2021)
- https://venturebeat.com/technology/adero-formerly-trackr-launches-new-smart-tag-system-with-proactive-notifications (Adero rebrand, 2018)
- https://kimola.com/reports/trackr-pixel-unveiling-the-impact-of-app-discontinuation-amazon-en-us-151109
- https://trackr.en.uptodown.com/android (package id + version history)
- https://diystuff.nl/embedded/trackr-bravo-teardown/ (hardware, 2024)
