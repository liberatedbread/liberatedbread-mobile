# Dropcam / Nest Cam (pre-Google-Home era) — DUD: verified cloud-locked, rejected

## Update 2026-12-27: the Dropcam HD has a hardware rescue
- [weegeeday/Dropcam-Rooter](https://github.com/weegeeday/Dropcam-Rooter) (MIT,
  last change 2026-09-15) roots Dropcams built on the Ambarella A5s, such as the
  2013 Dropcam HD, over micro-USB and without soldering. It boots a temporary
  kernel into RAM, then dumps, patches and reflashes the configuration partition.
- [weegeeday/Droprcam](https://github.com/weegeeday/Droprcam) (MIT, last change
  2026-09-03) then replaces the camera's cloud client. It serves
  `rtsp://<camera-ip>/stream1`, plus an HTTP API on port 8080 for night vision,
  LEDs, microphone and speaker. There is a
  [Home Assistant integration](https://github.com/weegeeday/Droprcam-HACS).
- Dropcam Pro support is planned there. The Nest Cams are not covered.
- It writes to flash, so it can brick a camera. Not tested here.

The verdict below still holds for **stock firmware**.

## Verdict
**Rejected.** No local protocol exists. Dropcam HD, Dropcam Pro, and the
first-gen Nest Cam Indoor/Outdoor stream exclusively through the Google/Nest
cloud — no RTSP, no ONVIF, no local HTTP API, no documented LAN surface.
SmartThings community (2016-07): "There is no local access to the Nest at
all, the only integration even with 3rd party apps is via the Google cloud."

## Kill date
Google ended all support on **2024-04-08** (announced 2023-04-07): Dropcam
and Nest Secure stopped working as networked devices; Nest-app access was
withdrawn. Units are now e-waste unless hardware-hacked: stock firmware has no
path to local streaming (see the update above for the Dropcam HD).
(Slashdot/PaidContent report 2023-04-07; PCWorld "left for dead" list 2025-02;
LightNOW recap 2026-02.)

## Newer Nest Cams — same answer
Google Home-era Nest Cams (2021+) use WebRTC via the cloud-mediated SDM
API; there is still no documented local third-party protocol. Local
streaming exists only to first-party surfaces (Nest Hub) and via the
proprietary Starling Home Bridge (HomeKit bridge appliance — their own
reverse engineering, not a documented local API on the camera).

## Why no APK triage
The Nest/Google Home apps contain no local protocol to extract — pairing and
streaming are cloud-relayed by design. MITM-of-cloud is out of scope for
this repo, so the lead ends here.

## Sources
- Slashdot (2023-04-07): Google ending Dropcam/Nest Secure support 2024-04-08
- PCWorld (2025-02-10): "10 killer smart home gadgets that were left for dead"
- LightNOW (2026-02-07): Dropcam cloud support ended 2024-04-08
- SmartThings community (2016-07-14): no local access to Nest cam at all
- Starling Home support doc (2024-07): local streaming only via their bridge
