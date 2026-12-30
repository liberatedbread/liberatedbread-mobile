# Weekly Device Sweeps

Every week the catalogue gets a short sweep: a few devices from the backlog
become validated specs, and the news since the last sweep is searched for
devices that are newly dying (cloud shutdowns, bankruptcies, withdrawn apps,
new paywalls, firmware that removes local access) or newly popular, where local
control is reasonably achievable. The backlog is
[Missing Devices](missing-devices.md); this page is the dated log on top of it.

Like the survey, each entry is a snapshot. Grep `device-specs/devices/`,
`research-notes/` and `targets/` before starting on anything listed here.
Claims marked *unverified* rest on a search snippet or a page that would not
load, and need checking before they go into a spec.

## 2026-11-18 (November 17 transport follow-up)

A bounded follow-up adds three reported/untested, identify-only protocol specs
without rewriting the earlier backlog snapshots. All include lifecycle,
credentials, remaining unknowns, owner-privacy boundaries and independent
synthetic vectors; no device, account, owner key, real MAC or health datum was
used.

| Spec | Transport and exact scope | Deliberate omissions / follow-up |
|---|---|---|
| [VanMoof S3 / X3](../devices/vanmoof-s3-x3.md) | Legacy `6acc55` BLE only, exported 16-byte key + one-byte user key ID, strict fresh two-byte challenges, AES-128-ECB/zero padding, authenticated battery/distance/speed/lock reads. Lock/unlock/bell-tone writes are advanced, attended and readback-gated. `tests/test_vanmoof_s3_x3_spec.py`. | No other VanMoof generation or `8e7f1a5x`; no assist, lights, alarm, speed/region, backup/reset/bonding or OTA. Needs a scrubbed GATT/authentication capture and current key-export check. |
| [Withings Body Smart WBS13 / Body Comp WBS12](../devices/withings-body-smart-comp-ble.md) | Read-only BLE WPP with exact-MAC mutual SHA-1, stored state/all reads, exponent values and per-user/time/type dedupe. WBS13 model `0x10` uses `00000024-5749-5448-0010-000000000000` and `SYNC_OK`; WBS12 model `0x12` uses FD77, service `00000000-0000-5749-5448-494e47530000`, WPP `00000004-0000-5749-5448-494e47530000`, and no `SYNC_OK`. `tests/test_withings_local_protocols.py`. | No delete, association, roster, unit, Wi-Fi, clock or firmware writes. WBS12 needs more than its one community hardware report; unknown types stay unnamed. |
| [Withings Body / Nokia Body WBS06](../devices/withings-body-wbs06-classic.md) | Incoming BlueZ BR/EDR listener on `00000001-e1ba-dfb7-c7f0-da2b149de289` and `00009990-0000-1000-8000-00805f9b34fb`; FragFsm RESET/DATA, mutual WPP, weight/time/battery only. CoreBluetooth and ESPHome BLE proxies are incompatible. Shared independent tests cover fragmented and coalesced frames. | No composition or `SYNC_OK`; no WBS06 v551/WBS05S patch claim or YourOwnWeigh replacement service. Needs a stock-firmware matrix and RESET/reset-retention checks. |

Independent review corrected two details in this follow-up: unlock now uses
VanMoofKit's explicit `awaitingUnlock` `0x02`, accepting only transitional 2
before eventual 0 within five one-second reads and documenting pymoof's
conflicting `0x00` as unproven. Withings dedupe now preserves groups by
`(time, attributed_user)`, types within each group, and reread suppression per
user/time/type; Bob 90 kg, guest 55 kg and Alice 65 kg at one timestamp all
survive in the regression.

The older [missing-device survey](missing-devices.md) now links the bounded
VanMoof spec and no longer claims older models or unimplemented controls. The
[keeping-alive guide](../keeping-devices-alive.md) likewise replaces its broad
"no Withings spec/local path" statement with these model- and transport-specific
routes and their existing-association-key requirement.

## 2026-11-01

A research consolidation pass over the latest local captures and recovered
apps. Two protocols are ready for the catalogue, one existing spec needed a
correction, and several tempting targets still need a different transport or
better evidence rather than a premature app claim.

### Added this week

| Spec | Origin | Notes |
|---|---|---|
| [Artiphon Orba 2](../devices/artiphon-orba-2.md) | `research-notes/artiphon-orba.*` + new Orba 2 app/protocol research | Corrects the old note's Orba-1 scope: the capture-verified map is Orba 2, with the recovered `com.artiphon.kestrel` companion. Standard BLE-MIDI, LSB-first 7-bit SysEx packing, zero-init CRC-16 and fragmented writes. Transport, quantization, tempo and FX; destructive erase commands are advanced. `tests/test_artiphon_orba_2_spec.py`. |
| [Petronics Mousr](../devices/petronics-mousr.md) | `research-notes/mousr-cat-toy.*` + recovered 1.0.7 app | Fifteen-byte command envelope, decimal command IDs (the second byte of a one-digit code is unresolved), Nordic UART and three-float32-LE drive vectors. Stop and chirp are fixed commands; movement is advanced and drive units/ranges stay unclaimed. Notifications and auto-mode layouts remain open. `tests/test_petronics_mousr_spec.py`. |

The schema now carries `float32` for fields and command parameters, closing
the gap previously recorded for Hot Wheels and Mousr, and names the
`orba_sysex_ble_midi` framing scheme.

### Corrections and research-note updates

- **Hot Wheels id Race Portal**: the recovered official app identifies the
  `000a` service as MPID session setup and `000b` as signed-image OTA. The
  manufacturing token is variable-length per the app analysis (136-byte
  generation one, at least 182 bytes in another format). The community
  note's 148-byte read is kept as an observation from its unit; it matches
  neither format and is unexplained. The read-only community control path remains valid and no
  official command write is offered. The speed field is now `float32`; its
  unit is still unresolved.
- **Wilson X**: assigned to the `fa10` three-axis family, not 94Fifty or the
  `aa80`/`fd40` 9-DoF variants. Mode-1 signed axes and mode-6 five-sample
  magnitudes are recorded in `research-notes/wilson-x-basketball.*`. Decoder
  selection needs hardware/firmware evidence, and offline first-run
  onboarding is unproven, so this is not yet an app spec.
- **Lattis Ellipse**: mapped the V2 session, controls and sensors. Its
  challenge uses MD5/SHA-256, not AES. Existing account/lock records can work
  locally; fresh server-signed provisioning is the unsolved boundary. Do not
  send lock commands without a validated owner session.
- **Sleep Number**: Fuzion and MCR are separate BLE protocols, not one bed
  API. Auth-before-notify, MCR address binding and movement cancellation are
  documented in a new research note. No motion UI until a read-only session
  and stop/cancel behavior are verified.
- **Eye-Fi**: mapped the card-initiated HTTP/SOAP receiver on TCP 59278 and
  mounted-card configuration channel. A phone controller needs a secure LAN
  server, not an outbound camera client; legacy tar extraction is unsafe to
  copy. No app transport is added by this research alone.
- **Spotify Car Thing**: bridgething now has a documented v2 MessagePack/JSON
  protocol over RFCOMM, iAP2 and WebSockets. Mira is standalone after custom
  firmware; stock firmware remains unrescued. Custom firmware is destructive,
  and this does not justify a stock-protocol app claim.
- **Decent Espresso DE1**: the vendor already publishes the app and local
  BLE/LAN options; consolidate/link those first. **Dreem 2** has prior-art
  raw-BLE streaming but still needs the write sequence and capture evidence.
  **Pantelligent** now has a [spec](../devices/pantelligent.md) from its app.
  **Lockitron Bolt** lacks a proven local pairing/key path, so it has none.

### Additional research integrations

A second pass over the newly validated research packs added two receive/read
protocols and corrected two existing specs. All four remain untested on
hardware by this project; passing upstream or synthetic checks are not
relabelled as physical verification.

| Spec | Origin | Notes |
|---|---|---|
| [Qingping / ClearGrass stock BLE sensors](../devices/qingping-stock-ble.md) | `qingping-ble` 1.3.0 parser and fixtures, 2026-11-01 | Passive stock `0xFDCD` service data, 20 model IDs, complete TLV framing and units. Corrects two older assumptions: CGDK2 is supported, and TLV `0x18` is a capability bitmap rather than CO2. Event packets update motion without overwriting illuminance. `tests/test_qingping_stock_ble_spec.py`. |
| [Ecosense / FTLab RadonEye RD200](../devices/ecosense-radoneye-rd200.md) | `rd200v2` + `radonpy`, 2026-11-01 | Both RD200 generations: V1 float32 pCi/L with command/length framing, configuration and chunked history; V2 exact-length uint16 Bq/m³ responses. Generation selection requires name plus GATT shape, no V1 opcode is reused on V2, and history erase is advanced. `tests/test_ecosense_radoneye_rd200_spec.py`. |

- **QardioArm**: the standard Blood Pressure Measurement characteristic uses
  indications. Enable the update mechanism the characteristic actually exposes
  and wait for confirmation; the Android port's hard-coded notification CCCD
  write is not a protocol requirement. Its incomplete SFLOAT handling likewise
  remains a client limitation, not wire-format evidence.
- **WeatherFlow Tempest**: completed the `obs_st`, legacy AIR/SKY, wind and
  lightning layouts. Tempest index 12 is rain over the **previous minute**, not
  a reporting-interval or daily total; short arrays and nulls stay unavailable.
  Added sensor-status bits and the lightning energy/distance quirks from the
  validated parser research.

## 2026-10-11

### Added this week

Four of the survey's [Do these next](missing-devices.md#do-these-next) picks:

| Spec | Survey item | Notes |
|---|---|---|
| [AM43 / A-OK Blind Motor](../devices/am43-blind-motor.md) | #2 | Every frame checked against the XOR rule; six match literal frames in am43-ctrl; `tests/test_am43_spec.py`. No BLE command to *set* travel limits is public. |
| [Instant Pot Smart Bluetooth](../devices/instant-pot-smart-bluetooth.md) | #1 | Follows OpenPot's code where its README disagrees; every disagreement is in `remaining_unknowns`. `tests/test_instant_pot_spec.py`. |
| [TiVo Network Remote](../devices/tivo-network-remote.md) | #17 | TCP 31339 remote only; Mind RPC is out of scope. TiVo's own PDF is offline, so facts come from openHAB and McBrine's client. |
| [Drobo NAS Status Daemon](../devices/drobo-nasd-status.md) | #15 | Read-only. The 16-byte header layout rests on one owner's reading of a single 5N2. |

One caveat on the survey's rows, found while writing them: the AM43 row says
the Blind Engine app is off Google Play, which could not be confirmed either
way. The Drobo row's "liquidated in 2023" is the Chapter 7 conversion of April
2023; the fuller timeline is Chapter 11 in June 2022 and the end of sales and
support on 27 January 2023.

### New candidates

Not in the repo or the survey as of this date.

**Orphaned or dying, with a local path**

| Device | Status | Risk | Local path | Public work | Catch |
|---|---|---|---|---|---|
| **Bose Sleepbuds II** | Bose stopped offering the Sleep app on 2025-07-21 ([Bose support](https://support.bose.co.uk/article/sleepbuds-ii-sleep-app-availability)). | A | Phone-direct BLE, one connection per bud: an audio service (`fdc34961-888e-4a93-abf1-b3490d8b231b`) and a settings service (`0xfe21`). | [SleepBuds2Revival](https://github.com/chillee151/SleepBuds2Revival) | No licence on the repo: derive facts only. Tested on one firmware. Keep sound upload and DFU out of scope. |
| **Äike T e-scooter** | Vendor bankrupt ([nns.ee, 2026-01-06](https://blog.nns.ee/2026/01/06/aike-ble/); [The Register](https://www.theregister.com/security/2026/01/16/bankrupt-scooter-startups-single-key-controlled-everything/4963667)). | A | Phone-direct BLE with a SHA-1 challenge-response. | nns.ee write-up | **Handle with care**: the key is identical across the fleet, so a spec is also "unlock any Äike". Owner-held scooters only. |
| **Lexie and Eargo OTC hearing aids** | LXE Hearing is winding down US operations; Lexie's app and cloud were due off 2026-10-08, Eargo's 2026-10-22 ([HearingTracker](https://www.hearingtracker.com/news/lxe-announces-discontinuation-of-eargo-and-lexie-what-users-know)). Whether the 10-08 removal happened is *unverified* (the Play listing still resolved on 2026-10-11). | A | App v9 is said to keep working with its local on-device controls; whether that is a phone-direct Bluetooth link is not stated. | None found | **Research target**, and a medical device. The most time-sensitive item here: captures are only possible while v9 apps still work. |
| **Ampler e-bikes** (Curt, Stout, Axel) | Ampler Bikes OÜ filed for bankruptcy around 2026-05-15 ([ERR News](https://news.err.ee/1610024830/estonian-electric-bicycle-maker-ampler-bikes-files-for-bankruptcy)). | A | The app pairs over BLE; protocol unknown. | None found | **Research target.** Check first whether an existing drive spec already covers its electronics. |

**New or popular, with a local path**

| Device | Status | Risk | Local path | Public work | Catch |
|---|---|---|---|---|---|
| **Besen BS20 EV charger** | Home Assistant core integration in 2026.9; CVE-2026-9394 (weak PIN requirements on the BLE handler), -9395 (credentials exposed over BLE and UDP) and -9398 (capture-replay authentication bypass), all on firmware up to 20260426. | C | BLE GATT ("ACP#"), 6-digit PIN that is often left at 123456. The UDP path on Wi-Fi rests on the CVE text only; the HA integration is BLE-only. | HA `besen` integration | Cap current at the wiring maximum; tell owners to change the PIN. |
| **Yarbo yard robot** | Active; May 2026 security flaws; an official "Open Platform" promised for early 2027. | C | Unauthenticated MQTT broker on the base station, TCP 1883. | [home-assistant-yarbo](https://github.com/markus-lassfolk/home-assistant-yarbo) (MIT) | Blades and auger: attended use only. The vendor may close the broker. |
| **ISEO Argo BLE locks** | HA core integration in 2026.9. | C | Phone-direct BLE with an EC key exchange; the client enrols with the physical master card. | [iseo-argo-ble](https://github.com/FezVrasta/iseo-argo-ble) | Enrolment must be explicit and owner-only. |
| **Elegoo Centauri Carbon** | Active, very popular printer. | C | SDCP WebSocket (and HTTP upload) on TCP 3030, UDP discovery on 3000; the MJPEG stream's port (3031 in the docs' example) comes from the printer's reply. Centauri Carbon only: the CC2 reportedly uses MQTT 1883 and MJPEG on 8080 (*unverified*). | [OpenCentauri](https://github.com/OpenCentauri/OpenCentauri) (MIT) | Heaters: attended use. |
| **Nubert nuControl X-2 / nuPro X** | Active. | C | Phone-direct BLE, one connection. | [nubert-ble-homeassistant](https://github.com/DatNoHand/nubert-ble-homeassistant) (MIT) | Small; the author used AI-assisted RE, so re-check opcodes. |
| **Marstek Venus C / D / E batteries** | Active. | C | Vendor "Open API" on UDP 30000, enabled per device with a community tool (Venus Monitor). | [ha-marstek-local-api](https://github.com/jaapp/ha-marstek-local-api/) | Whether the vendor publishes the API is not established; if it does, link rather than spec. Power setpoints need limits. |
| **Mahle X35 / X35+ / X20 (ebikemotion) drives** | Active. | C | Phone-direct BLE, read-mostly (one write: a switch that powers the bike down). Tested on two bikes only. | [ha-mysmartbike_ble](https://github.com/ReneNulschDE/ha-mysmartbike_ble) (MIT) | Leave out any assist or speed-limit writes. |
| **Hot Spring spas (Connected Spa Kit 2)** | HA core integration in 2026.9. | C | Local polling of the home network adapter. | HA `hotspring` integration | Wire format undocumented; read the integration. |
| **Even Realities G1 / G2 glasses** | Active. | C | Phone-direct BLE. | Gadgetbridge (G1); [even-g2-protocol](https://github.com/i-soxi/even-g2-protocol) (G2 only) | AGPL and unlicensed sources: derive facts only. |
| **Harbor Sleep baby monitor** | HA integration in 2026.8. | C | Mutual-TLS on the LAN with a client certificate exported from the app. | HA integration | Research target; never commit a captured certificate. |
| **Unitree Go2 robot dog** | Active. | C | Local WebRTC; per-device AES key on recent firmware. | [unitree_webrtc_connect](https://github.com/legion1581/unitree_webrtc_connect) | Handle with care (locomotion). |
| **TRMNL e-ink display** | Active; the vendor supports bring-your-own-server. | C | Device polls a self-hosted HTTP server. | [TRMNL developers](https://trmnl.com/developers) | Vendor-documented: link, don't spec. |
| **LEGO SMART Play brick** | Launched 2026-03-01. | C | Encrypted BLE between bricks. | Teardowns only | Research target. |

### Status changes to items already listed

- **Neato Botvac**: heise reported the cloud phase-out in the week of 2025-10-06 ([heise](https://heise.de/-10748987)), earlier than the survey's late-December date. Vorwerk's exchange programme (a Kobold VR7 for EU owners who bought since May 2023 and used the cloud features) is on Neato's own support site.
- **Melnor RainCloud**: Home Assistant 2026.10 removed the integration because the cloud no longer responds ([release notes](https://www.home-assistant.io/blog/2026/10/07/release-202610/)), confirming the survey's April 2026 date.
- **SolarEdge**: the same release dropped SolarEdge Local and added a core SolarEdge Modbus integration, which backs the survey's "Modbus TCP is the durable path". The entry should be re-scoped to Modbus.
- **Tesla Powerwall**: a 2026-09-17 community report says local interfaces were disabled on the customer Wi-Fi after a Powerwall 2 to 3 swap ([HA community](https://community.home-assistant.io/t/recent-tesla-powerall-3-firmwares-remove-local-api-support/1025423)); firmware version not given.
- **Sleep Number**: the sale to SNBR Inc., an affiliate of Sleep Country Canada, was approved 2026-07-20 and closed 2026-07-31 ([Davis Polk](https://www.davispolk.com/experience/sleep-number-sale-sleep-country-canada)); the new owner's plans for the SleepIQ cloud are unknown.
- **Owlet Smart Sock 2**: Owlet's own page now confirms the 2025-04-08 cutoff ([Owlet support](https://support.owletcare.com/hc/en-us/articles/34468745952141-Smart-Sock-2-Support-Ended-USA)).
- **Wallbox**: the restructuring plan became final in July 2026 after a new equity raise, easing the going-concern risk the survey cites.
- **Sense monitor** (`research-notes/sense-monitor.yaml`): Sense's own help centre says consumer monitor sales ended 2025-12-31 or when stock ran out. Still cloud-only, so the note's verdict does not change.
- **TiVo**: one-button and automatic SkipMode end 2026-11-02 in favour of a paid add-on with a 30-day trial (trade press, September 2026); the network remote is unaffected.
- **Enphase Envoy**: a June 2026 Enphase community thread reports `/api/v1/production` and `/api/v1/consumption` stalling on firmware D8.3.5528 (an Envoy-S Metered, upgraded 2026-06-14; the page itself renders only as an error shell, so the detail is from the search snippet). The spec was observed on D8.3.5427; check on the next verification session.
- **Accell group** (Haibike, Ghost, Raleigh, Lapierre, Winora) was declared bankrupt on 2026-08-11. Their bikes use Bosch, Yamaha or Shimano drives, so the drive specs are the relevant coverage.

### No local path

Samsung's Korea-only SmartThings Tracker (service ends 2026-10-31), the
Limitless pendant (Meta acquisition; no public protocol work), Meta Ray-Ban's
paywalled Conversation Focus, Permobil wheelchairs (cloud API deprecated),
Hookii Neomow mowers (vulnerabilities only, no supported path), Spectrum Home
Security and Rad Power Bikes. Senec home batteries are a lead worth a targeted
look: EnBW is winding down new sales, and a community LAN API on Senec.Home V3
is *unverified*.

## 2026-10-11 (second pass)

A same-day second sweep, run after the first pass merged. It takes more of
the survey's [Do these next](missing-devices.md#do-these-next) picks, turns
three of last pass's candidates into specs, graduates one research note, and
opens eight `targets/` stubs for finds that have public work but no protocol
write-up yet.

### Added this week

Five more of the survey's [Do these next](missing-devices.md#do-these-next)
picks, one of last pass's new candidates, and one research note graduated.
Every spec is `testing: untested`; byte-level facts from client code are
`reported`.

| Spec | Survey item | Notes |
|---|---|---|
| [Enel X Way JuiceBox](../devices/enel-x-juicebox.md) | #3 | Plaintext JuiceNet UDP (v09u Gen 2, v07 Gen 1): 25-field status grammar, CMD reply with its 16-bit hash and base-35 check digits, telnet console on TCP 2000, three re-point routes (DNS override, router DNAT, telnet) each staged behind the SoftAP join. Both current commands `advanced` behind a `safety_advisory`: the charger clamps to its rating, not the wiring. The encrypted v09e/v08 firmware (June/Nov 2024) is recognised, not decoded. `tests/test_enel_x_juicebox_spec.py`. |
| [Sengled Wi-Fi Smart Bulbs](../devices/sengled-wifi-bulb.md) | #5 | Unauthenticated UDP 9080 JSON control (power, brightness, RGB, colour temperature 1-100, discovery broadcast); the setup-AP exchange at the bulb's fixed SoftAP address under RC4 with a fixed public key (`device_encrypted`); the stand-in-cloud replies and the `wifielement/<MAC>/…` MQTT vocabulary for a user-owned broker. Zigbee and BLE-mesh Sengled bulbs excluded. The brief's "WF863" model could not be verified; the Tasmota route is tied to ESP8266EX modules instead. Open: Kelvin endpoints of the 1-100 scale. `tests/test_sengled_wifi_bulb_spec.py`. |
| [Yummly Smart Thermometer](../devices/yummly-smart-thermometer.md) | #7 | XW2 (T1 dock + P1 probe): TLV service, one-byte challenge ping, probe frames with a reversed MAC, bit-rotation packing (20-bit core in 0.1 °F, 12-bit body in whole °F, 4-bit battery gauge) with 15 worked vectors, computed from the algorithm and labelled `hypothesis`. XW3 (T3 + P3) from the app only, marked untested in `variants`. Food-safety `safety_advisory`. App shutdown 2024-12-18 (RE repo), site and apps 2024-12-20. `tests/test_yummly_smart_thermometer_spec.py`. |
| [Kano Coding Wand](../devices/kano-coding-wand.md) | #16 | Kano's own `@kano/devices-sdk` (MIT, npm, 2018) survives and names every UUID, so `openness: documented_api`; it settles the quaternion order (int16 LE, w x y z, ×1000) where two community clients disagree. Button, battery, vibration, RGB565 LED, keep-alive, orientation reset, magnetometer calibration, raw temperature, Nordic Secure DFU with both entry writes `advanced`. Administration 2023-06-06 (Gazette). Gesture recognition out of scope. `tests/test_kano_coding_wand_spec.py`. |
| [Hot Wheels id Race Portal](../devices/hot-wheels-id-race-portal.md) | #18 | Read-only: `HWiD` name, three services under one base UUID, indications for car UID, serial, NDEF car-ID token (21 bytes, base64url) and a float32 pass value whose physical unit is unconfirmed and stays raw. Mattel discontinued the id system 2023-12-31 (vendor FAQ). The authentication service is recorded as wire facts only. Laps are a client-side derivation. `tests/test_hot_wheels_id_race_portal_spec.py`. |
| [Bose Sleepbuds II](../devices/bose-sleepbuds-ii.md) | last pass's candidate | One peripheral per bud: 12-byte Audio Data frame (play, stop, volume, timer), stored-sound list, clock sync, Settings flags and phone-free toggle, battery, Control Point opcodes (play-in-future, alarms, firmware queries). Sound upload and firmware activation under `out_of_scope` only. Link-layer security `unknown` at low confidence; the name matcher is low-confidence because no source recorded the factory name. Facts only from the unlicensed community client. |
| [QardioArm (A100)](../devices/qardio-arm.md) | graduated from `research-notes/qardio-arm.md` | SIG Blood Pressure service with a full SFLOAT, flags and status decode; vendor control bytes for start and cancel; Just-Works bond with the four ATT error codes that mean re-bond; pinhole bond reset as `factory_reset` and unpair. Medical `safety_advisory`. The original note's dates were loose: the app vanished about 2024-09-21 and returned, servers were intermittent from 2025-03-12 and down for good 2025-04-29. The research note stays as the dated trail. `tests/test_qardio_arm_spec.py`. |

Three schema gaps surfaced while writing them. One was closed in the same
PR after review: `advanced` was not a declared key on network `commands`,
so the JuiceBox current-limit flag validated only because command objects
are open; the schema now carries the same `advanced` / `advanced_reason`
contract there as on BLE commands and HTTP endpoints. Two remain, noted in
the specs' `remaining_unknowns`: `format.type` has no float (Hot Wheels
speed, Yummly XW3), and the BLE command vocabulary cannot express RGB565
packing (Kano `set_color` is unbound). Candidates for
[spec-evolution](../contributing/spec-evolution.md).

### Tracked for later (new `targets/` stubs)

Each has public code or a dated shutdown but not enough published protocol
to spec from; the stub records what is known and the first experiment.

| Target | Why | Public work | The gap |
|---|---|---|---|
| `fc-smarthome-lock` | Fingerchip / Fingercrystal fingerprint locks (FC SmartHome, Yi-Lock, eApartment, K3 apps). Risk C. | [fc-smart-home-assistant](https://github.com/JuanmanDev/fc-smart-home-assistant) (MIT, 2026-09): 0xfc/0xfe framing, AES-128-ECB per-device key, locks dial TCP 4067 when woken. | How an owner gets the per-device key without the vendor cloud; GATT UUIDs unpublished. A lock: unlock stays `advanced`. |
| `mycoolman-mcmr-fridge` | myCOOLMAN MCMR compressor fridges (MCMR43 confirmed). Risk C. | [mycoolman-ha](https://github.com/HeapsGoodTom/mycoolman-ha) (MIT, 2026-07). | UUIDs and frame layout live only in code; voltage scaling unverified; check the Alpicool family first. |
| `fermob-linkio-lamps` | Fermob Hoopik / MOOON! lamps on the Linkio BLE stack. Risk C. | [ha-fermob](https://github.com/edouardrosset/ha-fermob) (MIT, 2026-05). | The handshake is undocumented; other Linkio brands may share the spec. |
| `roca-inwash-toilet` | Roca In-Wash shower toilets. Risk C. | [roca-inwash-ha](https://github.com/IsaacVI/roca-inwash-ha) (MIT, 2026-08): service `fabaee02-…`, AES challenge keyed by a vendor constant XOR the MAC. | The vendor constant is a secret and stays out of the repo; models and firmware coverage. |
| `delonghi-pinguino-ble-remote` | De'Longhi Pinguino ACs whose remote is a BLE HID peripheral. Risk C. | [pinguino-ha-remote](https://github.com/bdherouville/pinguino-ha-remote) (MIT, 2026-06): an nRF52840 emulates the remote through the AC's SMP pairing gate. | Inverted shape: the AC is the central. The schema has no block for a peripheral *we emulate*; propose one before a spec. |
| `senec-home-v3` | SENEC.Home V2.1 / V3 batteries; EnBW is winding down SENEC sales. Risk B. | pysenec, pysenechome, ioBroker.senec, evcc: unauthenticated JSON POST to `/lala.cgi`, `fl_` hex IEEE-754 values. | Read-only by rule; some firmware dropped daily statistics or answers 405; V4 / Home 4 have no local API at all. |
| `lexie-eargo-hearing-aids` | LXE Hearing wind-down: Lexie app and cloud off 2026-10-08, Eargo 2026-10-22 ([BBB record](https://www.bbb.org/losangelessiliconvalley/quote/request-eargo-inc-415118), [HearingTracker](https://www.hearingtracker.com/news/lxe-announces-discontinuation-of-eargo-and-lexie-what-users-know)). Risk A. | None. | **Most time-critical item in the repo**: captures need a phone that still has the v9 app installed, signed in and synced. A follow-up pass the next day established that the cloud sits in front of the Lexie app's sign-in, not the BLE link, and that Eargo 5-8 aids have no radio at all (control is ultrasonic audio from the phone; BLE reaches only the charger). Medical device; settings within the fitting range only. |
| `ampler-ebike` | Ampler Bikes OÜ bankrupt ~2026-05-15. Risk A. | None. | Own drive electronics, so no existing drive spec applies; collect the APK while it is listed. |

### New candidates

Not in the repo or the survey before this pass.

| Device | Status | Risk | Local path | Public work | Catch |
|---|---|---|---|---|---|
| **Petlibro feeders** | A cloud outage from 2026-08-11 left feeders offline for days; the CEO said schedules run on-device ([Futurism, 2026-08-17](https://futurism.com/future-society/internet-connected-pet-feeders-go-down-cats-hungry)). | C | None known: Wi-Fi models are cloud-driven; whether the BLE on some models carries control is *unverified*. | None found | A capture target only if BLE control exists. |
| **my-PV AC•THOR / AC ELWA 2** | HA core integration in 2026.10. | C | Local HTTP JSON on the LAN, vendor-documented. | my-PV API docs; HA `mypv` | Vendor-documented: link, don't spec. |
| **KACO inverters** | HA core integration in 2026.10 (Modbus TCP). | C | Modbus TCP, vendor-documented register map. | HA `kaco_modbus` | Link, don't spec. |
| **Bitvis Power Hub; Theben Conexa 3.0** | HA core integrations in 2026.10 reading smart-meter HAN ports. | C | Local; the gateway protocols are the vendors'. | HA integrations | Check whether either is documented before anything else. |
| **Vitesy Shelfy** | HA core integration in 2026.10. | C | *Unverified* whether local or cloud. | HA `vitesy` | Read the integration first. |

### Status changes to items already listed

- **Samsung SmartThings**: free API access ends in October 2026; continued use of the cloud API needs a US$4.99/month Personal Plan, and Home Assistant says its integration is affected ([HA docs](https://www.home-assistant.io/integrations/smartthings), [Android Headlines](https://www.androidheadlines.com/2026/06/samsung-smartthings-api-monthly-fees-home-assistant.html)). The `smartthings-hub-v2` spec documents the hub's local surface, which is unaffected; the paywall is one more reason to finish it.
- **June Oven**: the shutdown happened as scheduled on 2026-09-22; Weber declined to open-source the stack ([Digg / The Verge](https://digg.com/tech/9q35hmwm)). The spec's "pair before the cutoff" route is now closed for anyone who did not.
- **Neato Botvac**: the cloud went off on 2025-10-06 ([heise](https://heise.de/-11206228)); Vorwerk's voluntary European exchange programme (a Kobold VR7 for Neatos bought since May 2023 and actively used) is confirmed, announced 2026-04-24 ([Neato support](https://support.neatorobotics.com/support/solutions/articles/204000080637-vorwerk-launches-voluntary-exchange-program-for-neato-customers-in-europe)). Last pass marked it *unverified*.
- **Lexie / Eargo**: the BBB record and HearingTracker's later article agree on 2026-10-08 (Lexie) and 2026-10-22 (Eargo), and extend support to 2026-10-22. Now a `targets/` stub (above).
- **Qardio**: graduated from `research-notes/qardio-arm.md` to a spec (above); technodabbler's 2026-05-19 post-mortem adds the Dutch entity's bankruptcy at its own request.
- **VanMoof**: still no primary source on whether the official key server runs; a third-party app (Mooflet, policy dated 2026-02-12) and Cowboy's Bikey still export the S3/X3 key after one login, so the survey's #4 remains feasible.
- **Fossil Hybrid HR**: no server-shutdown notice found; still time-sensitive, no change.

### No local path

Google Fit's APIs end in late 2026 (a platform, not a device). Fox Sports' smart-TV app closed 2026-05-07. Nothing else new.

## 2026-10-18

The first scheduled sweep. Both 2026-10-11 passes had merged, so the backlog
was re-read against main before picking.

### Added this week

Three more of the survey's [Do these next](missing-devices.md#do-these-next)
picks, all LAN hubs, one of them a graduated research note. Every spec is
`testing: untested`; wire facts from client code are `reported`.

| Spec | Survey item | Notes |
|---|---|---|
| [IKEA TRÅDFRI Gateway (E1526)](../devices/ikea-tradfri-gateway.md) | #19 | CoAP over DTLS-PSK on UDP 5684: mDNS `_coap._udp`, PSK enrolment with the label security code (`/15011/9063`), and the resource and key numbers for lights, outlets, blinds, groups and scenes, plus observe. Reboot and factory reset are `advanced`. Follows pytradfri and node-tradfri-client, which agree on paths and key numbers. Open: the DTLS cipher suite, the PSK idle-expiry rule and the blind stop value (the two clients send different values). `tests/test_ikea_tradfri_gateway_spec.py`. |
| [Hörmann BiSecur Gateway](../devices/hormann-bisecur-gateway.md) | #6 | UDP 4001 discovery, then hex-ASCII frames on TCP 4000 with a packet checksum and a transport checksum. The rule reproduces all 30 frames in halacs/BiSecur's tests, and every example in the spec was rebuilt from it with a placeholder MAC and an invented token. Scope is login, door list, position and status, and the impulse. The impulse is `advanced` and carries a `safety_advisory`. SEC Consult's 2020 finding (clear-text logins, takeover of a session from the LAN) is the `security_advisory`. User, port and Wi-Fi management are left out, and so is a door button entity, which the schema cannot bind to a port from the groups list. `tests/test_hormann_bisecur_gateway_spec.py`. |
| [Insteon Hub (2245-222 / 2242-222)](../devices/insteon-hub.md) | #22, graduated from `research-notes/insteon-hub.*` | Hub v2: HTTP on 25105 with the label's Basic auth, the send / buffer-read / buffer-clear endpoints and the 200-character ring buffer's read rules. Hub v1: raw modem frames on TCP 9761. Standard and extended frames, with the extended-message checksum, cmd1 values, link-database walk and linking. IM reset is `advanced`. No per-device light or switch entities: the hub's children come from a link-database walk, which `instances` cannot express. The Talos 2018 advisories on firmware 1012 are the `security_advisory`. Insteon Technologies still sells the 2245-222 (2026-10-18). The research note stays as the dated trail. `tests/test_insteon_hub_spec.py`. |

Corrections to the survey's rows, found while writing them:

- **TRÅDFRI.** IKEA did not stop updating the gateway in July 2024. Its FAQ
  says no new products or features after April 2024, because the gateway hit
  its memory limit, and promises support at least until June 2026. Gateway
  firmware kept coming after that: 1.21.44 (2025-07-01), 1.21.51 (2026-02-10)
  and 1.21.57 (2026-05-04), which IKEA's update feed still offered on
  2026-10-18. July 2024 matches only bulb-firmware releases.
- **BiSecur.** No Hörmann source dates the end of support. "End of 2023 /
  beginning of 2024" comes from halacs's README and nothing is cited behind
  it. A dealer says the gateway has not been sold since December 2020, and
  users saw an in-app change-over notice in October 2023.

Schema gaps that came up: `udp_broadcast.response_format` has no XML value
(BiSecur's discovery reply). No command envelope fits a hex-ASCII frame with
two checksums (BiSecur) or raw binary over TCP (Insteon v1). And no
`instances` shape fits a collection that returns a bare array of ids
(TRÅDFRI). Each spec notes its gap in `remaining_unknowns`.

### New candidates — orphaned or dying, with a local path

| Device | Status | Risk | Local path | Public work | Catch |
|---|---|---|---|---|---|
| **Withings Body+ scale** (and likely other Withings scales) | New paywall. Accounts created on or after 2026-10-13 need Withings+ (US$99.50/yr) for automatic sync to Apple Health, Health Connect and any third-party app, the developer API included. Older accounts are unaffected ([MacRumors, 2026-10-15](https://macrumors.com/2026/10/15/withings-plus-apple-health-syncing); Android Authority would not load). | B | Phone-direct over **Bluetooth Classic**, not BLE: the scale pushes each weigh-in with a per-user ID after an association step. One owner has it reporting to an original ESP32, with the scale's Wi-Fi removed ([didac.dev, 2026-09-03](https://didac.dev/blog/i-made-my-withings-scale-sync-to-home-assistant-without-the-cloud)). | The write-up only. Code "not uploaded yet" and no licence. Protocol details not published. | **Research target.** Classic BT is a shape the schema may not cover well. One unit, two profiles, AI-assisted reverse engineering. The survey's Withings row covers only the Steel HR watch, through Gadgetbridge. |

*Follow-up, 2026-12-29:* the Body+ row above is out of date. Two later
projects report its weight sync as BLE GATT, with code and licences; see
[Withings scales: who has worked out what](withings-wpp-landscape.md).

Nothing else qualifies. Sony's mocopi link app (leaves the stores 2026-10-28)
and Casio's GSW SYSTEM app (support ends 2026-10-31) are under *No local
path*.

### New candidates — new or popular, with a local path

| Device | Status | Risk | Local path | Public work | Catch |
|---|---|---|---|---|---|
| **Keto-Mojo GK+ glucose and ketone meter** | New HACS integration announced 2026-10-17 ([HA community](https://community.home-assistant.io/t/new-integration-keto-mojo-gk-glucose-ketone-meter-over-bluetooth/1029313)). Vendor active. | C | Phone-direct BLE on a vendor service `0003cdd0-0000-1000-8000-00805f9b0131` (not the SIG Glucose 0x1808). Commands go to `cdd2` and replies come on `cdd1`: unit, serial and all stored records as 9-byte records (time, value, meal flag, meal type). Control-solution results are flagged. One connection at a time. No pairing step is described. | [ha-keto-mojo](https://github.com/gjg4000-debug/ha-keto-mojo) (MIT; README says it was worked out independently and contains no vendor code) | Read-only and small, so a clean first spec. It is a medical device, so add a `safety_advisory`. Tested on one meter in mg/dL only. Frame bytes are only in the code. |
| **Easee wall chargers** (Charge Max tested; others claimed) | Community BLE integration first posted 2026-09-13, still active on 2026-10-07 ([HA community](https://community.home-assistant.io/t/easee-ev-charger-ble-integration/1024958)). The company is stable: new majority owner May 2026 and back in profit. | C | Phone-direct BLE with a PIN handshake. The PIN is on the label, not the app password. Errors are named `JPakeError`, which suggests J-PAKE (*unverified*). State, Config and Debug channels. Writes cover current limits, phase mode (1/auto/3), cable lock, LED, reboot and local RFID keys. One BLE connection; the charger must be advertising ("always on", or a 5 s button press). | [ha-easee-ble](https://github.com/parrel/ha-easee-ble) and [easee-ble](https://github.com/parrel/easee-ble) (both MIT) | No protocol doc; everything is in code. Current and phase writes need `advanced` plus a wiring-limit `safety_advisory`. Settings sync both ways with the cloud. Very large European installed base. |
| **Bluetooth SIG Mesh lights and plugs** (generic; tested on a Tuya tunable-white bulb) | New HACS integration posted 2026-10-15 ([HA community](https://community.home-assistant.io/t/aoi-bluetooth-sig-mesh-local-control-of-bluetooth-mesh-lights-and-plugs-no-hub-or-cloud/1029038)). | C | Standard SIG Mesh through a GATT proxy node: provisioning (no-OOB only), Generic OnOff, Light Lightness and Light CTL. | [ha-aoi-sig-mesh](https://github.com/pratikthorat/ha-aoi-sig-mesh) (MIT, forked from tuya-ble-mesh, MIT) | The Bluetooth SIG publishes the protocol: a profile-style spec (like `bthome-v2` / `matter-device`) that links to it, not a reverse-engineering effort. Covers the many no-name Tuya "BLE mesh" devices. Telink proprietary mesh (survey #13, AwoX) is a separate protocol. Network keys must be placeholdered. |

Considered and left out: `hlmblue` / `helium-air-ble` (a BLE air conditioner
whose brand the README does not name; GPL-3.0, 0 stars, control blocked on a
per-unit passkey). Thin until the brand is known.

### Status changes to items already listed

- **Orbit B-hyve** (survey row): a new, broader MIT integration was announced on 2026-10-10 ([HA community](https://community.home-assistant.io/t/local-only-orbit-b-hyve-integration-for-home-assistant-over-bluetooth-le/1028201); [orbit-bhyve-ble](https://github.com/ljmerza/orbit-bhyve-ble), 125 commits). It actuates HT25, HT25G2 and HT25A (Gen2, verified 2026-09-14), HT31 and HT32A, and decodes HT34A; some families use protobuf. AES-128-ECB keystream with a `sum(plaintext)+magic+len` trailer. The per-mesh key is fetched from the cloud once, at setup. This makes the survey's "one 12-star repo" caveat out of date and makes B-hyve a stronger spec pick.
- **Lexie / Eargo**: Eargo's app removal and cloud deactivation on **2026-10-22** still stands ([BBB](https://www.bbb.org/losangelessiliconvalley/quote/request-eargo-inc-415118)), four days from now. No source confirms that the Lexie removal on 2026-10-08 happened (*unverified*). Nothing new on the protocol.
- **Tesla Powerwall**: pypowerwall (MIT) now says that from firmware **25.10.0** Tesla no longer supports routed access to the TEDAPI endpoint at the gateway's fixed address, so a client must join the gateway's own Wi-Fi AP ([pypowerwall](https://github.com/jasonacox/pypowerwall)). The README gives no date for this. It matches the 2026-09-17 Powerwall 3 report and is not new this week.
- **Senec**: this adds detail to the existing target, not news from this week. New-customer business stopped 2026-07-14, E4/P4 orders closed end of August 2026, and installs must be done by 2026-12-31. Service and warranties continue. The article says nothing about the app or cloud ([pv magazine, 2026-07-14](https://www.pv-magazine.de/2026/07/14/enbw-findet-keinen-investor-neukundengeschaeft-von-senec-wird-eingestellt/)).
- **Samsung SmartThings**: no source yet confirms that billing actually started in October. The latest coverage is from June.
- **TiVo SkipMode**: no change. It still ends 2026-11-02, and the price of Premium Auto Commercial Skip is unpublished ([Cord Cutters News](https://cordcuttersnews.com/tivo-plans-to-end-free-automatic-commercial-skipping-in-november-tests-paid-premium-replacement-service/)).
- **No news found this week** on Enphase firmware, Sleep Number / SleepIQ, Petlibro, the VanMoof key server or the Fossil Hybrid key server.

### No local path

Sony mocopi link app: it leaves the stores 2026-10-28, but the sensors still
work with the main mocopi app and PCs move to Sensor Data Receiver
([Sony](https://xyn.sony.net/en/news/20251028)). Casio G-SQUAD PRO GSW-H1000:
support for the GSW SYSTEM app ends 2026-10-31. It is a Wear OS watch
([Casio](https://world.casio.com/support/info/2026/0406/)). Execulink Smart
Home (Canada): the app and self-monitoring end 2026-12-30, and the operator
says the devices keep working locally (operator platform, *unverified*
detail). Zeabur: a cloud host, not a device.

## 2026-10-25

### Added this week

Two finds from earlier sweeps and one more *Do these next* pick. Every spec
is `testing: untested`; wire facts from client code are `reported`.

| Spec | Source | Notes |
|---|---|---|
| [Keto-Mojo GK+ Glucose & Ketone Meter](../devices/keto-mojo-gk-plus.md) | 2026-10-18 candidate | Read-only BLE on a vendor-base service (`0003cdd0-…-00805f9b0131`): fixed request frames for unit, serial and the full record dump, and the 9-byte result record (date and time, a value in two base-100 bytes, meal marker, type: glucose, ketone or control solution) with units and scales in fields. The frame check is a *hypothesis*: the client only sends fixed frames, and CRC-16/MODBUS sent as nibble bytes is the one rule found that reproduces all four. No entities: one notify channel carries every reply, and a "latest reading" needs filtering the schema cannot state. Medical `safety_advisory`. `tests/test_keto_mojo_gk_plus_spec.py`. |
| [Orbit B-hyve Bluetooth Hose Timers](../devices/orbit-bhyve-ble.md) | survey table row; 2026-10-18 status change | The 20-byte handshake, the AES-128-ECB counter keystream with its sum trailer, and two families: HT25-0000 (binary mesh frames, magic 0x10) and the protobuf family (HT25G2, HT25A, HT31, HT32A, HT34A; magic 0x11, CRC-16/XMODEM over header, length and payload, which corrects upstream's prose). Zone start with bounded durations, stop, status and battery. The per-mesh network key is exported once from the owner's Orbit account and is a stored credential; every vector uses an invented key. `tests/test_orbit_bhyve_ble_spec.py`. One reference project, knobunc/ha-orbit-bhyve-ble, returned HTTP 451 (unavailable for legal reasons) on 2026-10-25; nothing here depends on it. |
| [LIVISI SmartHome (SHC 1 / SHC 2)](../devices/livisi-smarthome.md) | #8 | Local SmartHome API: token login on 8080 with the published client constant, device, capability and state reads, `POST /action` for switches, dimmers, shutters and thermostats, and the WebSocket event stream (9090 on SHC 2, 8080 on SHC 1). Firmware minimums and default passwords per generation. Restart is `advanced`. Per-device entities are left out: the device lists are JSON arrays, which `instances` cannot enumerate. Status: servers off 2024-03-01 (heise, digitalzimmer); Local SmartHome since 2022-09-26; no insolvency notice found. `tests/test_livisi_smarthome_spec.py`. |

Schema gaps that came up, each in its spec's `remaining_unknowns`: a frame
check sent as nibble bytes (Keto-Mojo), an encrypted envelope and a
CRC-16/XMODEM role (B-hyve), and `instances` over a JSON array (LIVISI, as
with last week's BiSecur).

### New candidates — orphaned or dying, with a local path

None this week. The nearest is SPAN, below, where the change is a vendor-managed API migration and nothing is being orphaned.

### New candidates — new or popular, with a local path

| Device | Status | Risk | Local path | Public work | Catch |
|---|---|---|---|---|---|
| **Yogasleep / Marpac Dohm Connect** white-noise machine | Active, but the "Marpac Connect" app looks neglected. Store reviewers call it "essentially decommissioned", which is *unverified* and undated. The HACS integration's latest release, v0.4.4, was committed 2026-10-17 ([commits](https://github.com/martinemde/dohm-ble/commits/main)). | C (drifting to B) | Phone-direct BLE that needs bonding. Service `00005600-d102-11e1-9b23-00025b005aa5` has one write+notify characteristic, `…5601…`. Commands are ASCII ending in `$` (`LETTER[,ID[,VALUE]]$`, lowercase to query, uppercase to set). `i$` returns the device ID that every other command needs. It covers power (`m`/`M`), speed 1–10 (`s`/`S`), name, clock (`T`) and three schedule slots (`p`/`P`). Replies are `OK$`, a typed report, or `Failed NN$` ([protocol.md](https://raw.githubusercontent.com/martinemde/dohm-ble/main/docs/protocol.md)). | [dohm-ble](https://github.com/martinemde/dohm-ble) (MIT; 2 stars) | Small and clean, and a good one-session spec. Replies carry no request IDs, so read state back after writes. `t` and `I` come from the APK and are unproven. The app allows only one connection. The checks were against Marpac Connect for Android (v1.0.7 line) and one capture dated 2026-06-02. |
| **INIM SmartLiving alarm panels with SmartLAN/G board** | A new custom integration was posted 2026-10-25 ([HA community](https://community.home-assistant.io/t/inim-smartlan-g-smartliving-alarm-panels-local-polling-custom-integration-looking-for-testers/1030280)). The vendor is active. | C | Plain HTTP to the SmartLAN/G board's own web interface on the LAN. It logs in with username, password and a *user* code; with the installer code the panel returns no outputs. The login token appears to be static. Covers partition arm and disarm (away, home, night), outputs, zone exclusion and alarm-memory reset. The SmartLAN/SI has no web server and is not supported. | [ha-inim-smartlan-g](https://github.com/Mystikal91/ha-inim-smartlan-g) (MIT; 0 stars; endpoints in `docs/protocol.md`, not yet read) | Tested on one SmartLiving 515, and the author asks testers to try writes only while disarmed. It is a security system, so arm, disarm and bypass must be `advanced`, with a `security_advisory` about plain HTTP and the static token. The board is slow and fragile, so requests have to be serialised. |
| **Fraimic e-ink frames** (13.3" and 31.5" Spectra 6) | Vendor active. On 2026-10-21 the integration opened an issue for a local stand-in for Fraimic's cloud polling and voice-upload protocol ([issue #84](https://github.com/kristofferR/ha-fraimic-eink/issues/84)). | C | Unauthenticated local HTTP image upload (`/api/image` on firmware ≥0.2.28, multipart `/upload` on older firmware, `/wifi-stats`). Stock firmware still needs internet reachability (a periodic TCP probe to a public DNS resolver, DNS and NTP). Blocking it can make the frame fall back to an open setup AP. | [ha-fraimic-eink](https://github.com/kristofferR/ha-fraimic-eink) (MIT; 1 star, 526 commits) | The cloud emulator targets `/api/v1/` over HTTPS for the vendor host and is only planned. The local upload path can be specced today. Note the open-setup-AP fallback in `security_advisory`. Low priority. |
| **SPAN smart panels** (MAIN 32 now; MAIN 16/40, MLO 24/48 promised for H2 2026) | SPAN's own blog says the old undocumented local APIs and dashboards "will be deprecated as of December 31, 2026" ([SPAN, 2026-02-23](https://www.span.io/blog/introducing-span-api-and-span-home-on-premise-public-beta)). A community issue opened 2026-10-19 quotes the panel's own `/api/openapi.json` on firmware r202639: "v1 REST endpoints are deprecated and will be removed on 2026-12-31". It also says the 2026-10-14 update broke app control ([a2w-control #199](https://github.com/ckrohg/a2w-control/issues/199)). | B for v1 REST clients; C overall | Vendor-documented replacement: eBus / Homie 5 over MQTT-TLS on TCP 8883, credentials from the REST v2 API (HOP passphrase, or the door-switch bypass), mDNS `_ebus._tcp` ([SPAN-API-Client-Docs](https://github.com/spanio/SPAN-API-Client-Docs)). | [span-hass](https://github.com/electrification-bus/span-hass) (MIT); [SpanPanel/span](https://github.com/SpanPanel/span) (the widely used HACS integration on the old API) | **Vendor-documented: link, don't spec**, as with TRMNL and my-PV. Worth one line in the survey, because every v1 REST client (including the popular HACS integration) breaks at year end. Relay writes switch real breakers. |

Considered and left out:

- **Plejd** (`ha-plejd`, MIT, 0 stars): the mesh key comes from the vendor cloud, and nothing dates the work to this week.
- **MicroAir EasyStart Flex** (`microair-bt`, MIT, hardware test 2026-09-21): an RV soft starter; not news this week.
- **BlueShark**: a reverse-engineering toolkit, not a device.
- **Imou vacuum**: uses the vendor Open Platform, which is cloud.
- **Anker eufy Home Security**: a pure-Python integration whose local status is not stated.
- **WityPower wallbox**: an existing tuya-local config.
- **Tilia's legacy heating write-up** (2026-10-13): the brand is unnamed and no code is published.

### Status changes to items already listed

- **Eargo / Lexie** (`targets/lexie-eargo-hearing-aids.md`): both removal dates have passed, but on **2026-10-25** every listing still resolved on the US storefronts. Eargo Play `com.eargo.app.android` (last updated 2026-09-18) and App Store id1529890348 both still show "will be removed from the store on October 22, 2026". Lexie Play `com.hearxgroup.lexie` (2026-09-01) and App Store id1525380701 both still show "October 8, 2026". LINK by Eargo, Play `com.eargo.link.release`, is in the same state. Whether the **cloud** went off on 2026-10-22 is *unverified*: no user report or independent coverage was found. The BBB notice ([BBB](https://www.bbb.org/losangelessiliconvalley/quote/request-eargo-inc-415118)) remains the only primary source, and a retailer adds that the online manual archive goes offline 2026-10-30 (*unverified*). HearingTracker's news desk now just says "Eargo has shut down". **The capture window may still be open: installs from the stores still seem possible.** If any owner can help, do it now.
- **Neato Botvac** (`research-notes/neato-botvac-d-series.md`): a self-hosted replacement cloud, **Vacuula**, shipped its first release in mid-October ([vacuula/vacuula](https://github.com/vacuula/vacuula), **AGPL-3.0**, 176 stars; [Adafruit, 2026-10-19](https://blog.adafruit.com/2026/10/19/a-custom-server-for-the-undead-robot-vacuum-cleaners/) (403 to fetch); [OSFY, 2026-10-21](https://www.opensourceforu.com/2026/10/vacuula-revives-disconnected-neato-robot-vacuums/)). Its README lists Gen3 D3–D7 **and Gen4 D800/D8/D9/D10** as supported, which contradicts the note's line "Do not buy D8+ for local control". The original Botvac Connected is not yet supported. The README lists server ports 80 (web, API, installer), 335 (Gen3 robots) and 3443 (Gen4 robots), and a separate installer re-points each robot. An OpenNeato PR (Leicas/OpenNeato #35) hands a UART-bridged robot over to a Vacuula server. The AGPL code is for deriving facts only. The note and the survey row should be updated, and the robot-to-server protocol on 335 and 3443 could become a spec.
- **VanMoof S3/X3** (survey #4): the legacy key-export host `my.vanmoof.com` no longer resolves. The same v8 endpoints (`/authenticate`, `/getCustomerData?includeBikeDetails`) still answer, with the same API key, on `api.vanmoof-api.com` ([ha-vanmoof PR #2](https://github.com/BobMcGlobus/ha-vanmoof/pull/2), posted 2026-10-14, merged 2026-10-16, released as 0.16.3). This is community-reported and was tested on one account. Older key exporters pointing at the old host are now broken. The one-time key export still works.
- **Withings**: no reversal. Withings defends the paywall as "a matter of survival" ("Aujourd'hui, la valeur, c'est la donnée", digital product manager Vincent Brand, via [Journal du Geek, 2026-10-20](https://www.journaldugeek.com/2026/10/20/withings-rend-payant-ce-qui-etait-gratuit-et-provoque-la-colere-de-ses-clients/)). Strava sync is also covered. The European price is €9.99/month or €99.99/year, and CSV/PDF export stays free. A 200+ comment thread is on [Withings' own community](https://support.withings.com/hc/en-us/community/posts/51887047154577-Unacceptable-Apple-Health-Sync-is-now-behind-a-99-year-paywall-for-new-accounts). The didac.dev Body+ code is still unpublished (checked 2026-10-25).
- **Samsung SmartThings API**: still no source confirms that the Personal Plan or billing went live in October. The [HA docs](https://www.home-assistant.io/integrations/smartthings/) still describe it as upcoming, and no October post from Samsung was found.
- **Tesla Powerwall**: pypowerwall's API.md now lists a `V2026_06` query set (a Tesla-signed GraphQL/bearer path). It also cites issue #354: two UK Powerwall 3 units on firmware 26.x answered on their home LAN address with no vendor-subnet route. This is a single report and *unverified*; it softens the 25.10.0 "AP-only" picture ([pypowerwall](https://github.com/jasonacox/pypowerwall)).
- **Senec**: [Verbraucherzentrale Niedersachsen](https://www.verbraucherzentrale-niedersachsen.de/node/126235) (as of 2026-10-06) confirms new-customer business has stopped and open orders ship by 2026-12-31. Nothing on the app, mein-senec or the cloud.
- **No news found** on TiVo SkipMode (still ends 2026-11-02, price unpublished), Sony mocopi link (2026-10-28) or Casio GSW SYSTEM (2026-10-31). The same goes for Samsung SmartThings Tracker Korea (2026-10-31), Sleep Number / SleepIQ, Enphase firmware and the Fossil Hybrid key server. Gadgetbridge moved to Codeberg in February 2026, which is not news.

### No local path

- **Pixel Watch 2/3 LTE**: Safety Signal ends 2026-12-12 ([Android Authority](https://www.androidauthority.com/google-pixel-watch-2-3-lte-safety-signal-end-of-support-3721392/)). It is a carrier feature.
- **Arc browser** (ends 2026-12-22): not a device.
- **Cambium cnMaestro Cloud** (enterprise APs, end of October 2026, *unverified*): there is an on-prem controller; enterprise gear, out of scope.
- **wibutler** (DBT insolvency 2026-07-17, [Dr. Web](https://www.drweb.de/smart-home-plattform-wibutler-insolvenz/)): older than this window, and operations continue. EnOcean/Z-Wave devices behind it already have local paths. Worth a separate look only if the platform's servers are announced off.

## 2026-11-01 (weekly sweep)

The routine sweep for this date. A separate research pass on the same day is
logged in [2026-11-01](#2026-11-01) above.

### Added this week

Two *Do these next* picks and one category-table row that this week's news
made urgent. Every spec is `testing: untested`; wire facts from client code
or vendor notes are `reported`.

| Spec | Source | Notes |
|---|---|---|
| [SolarEdge Inverters (Modbus TCP / SunSpec)](../devices/solaredge-modbus-tcp.md) | category table (re-scoped from SetApp `/web/v1` to Modbus, as the 2026-10-11 entry asked); news below | Turning Modbus TCP on (SetApp: port 1502; display inverters: 502), unit id 1, the reported `_solaredge-modbus._tcp` announcement, the Modbus TCP header, the SunSpec common block at 40000 and inverter models 101/102/103 with scale factors, Synergy model 160 and meter models 201–204. Power-limit, export-limit and commit writes are `advanced`, with a `safety_advisory`. One client at a time and a 2-minute idle drop, per SolarEdge's own note. Five read-only sensors. `tests/test_solaredge_modbus_tcp_spec.py`. |
| [Apple AirPort Extreme / Time Capsule / Express (ACP)](../devices/apple-airport-acp.md) | #11 | Bonjour `_airport._tcp`, the 128-byte ACP header with both Adler-32 checksums, the legacy XOR password key, SRP-6a login with AES-128-CTR session keys, the property element framing and a property catalogue. Reads (name, status, WAN address, log); rename and reboot are `advanced`. A `security_advisory` (reported) for the legacy password encoding, citing airpyrt-tools. Flashing is left out. `tests/test_apple_airport_acp_spec.py`; the rules were cross-checked against node-acp's own vectors, none of which are copied in. |
| [Philips Wi-Fi Air Purifiers and Humidifiers (encrypted CoAP)](../devices/philips-air-coap.md) | #12 | CoAP on UDP 5683: `/sys/dev/sync` counter exchange, observed `/sys/dev/status`, `/sys/dev/control`. The envelope is AES-128-CBC with key and IV taken from the MD5 of a published constant plus the counter, and an unkeyed SHA-256 trailer (the survey row's "HMAC" wording is wrong). Three key sets as variants (classic names, `D03-xx`, compact `D03xxx`), with fan, mode, speed, child lock, display, timer, air quality, humidity, water and filter entities per set. Older HTTP and plain-CoAP generations are named, not specified. Which firmware removes local access is still unsourced. `tests/test_philips_air_coap_spec.py`. |

Schema gaps that came up, each in its spec's `remaining_unknowns`: no binary
socket-frame or Modbus register block (SolarEdge, AirPort), no
"register × 10^scale-factor" state mapping for entities, no field for a
one-client-at-a-time device, no CoAP transport block or encrypted-CoAP body
scheme (Philips), no DHCP discovery method, and no way to tie a command to a
variant.

### New candidates

None worth a row this week. The searches turned up no new cloud shutdowns,
bankruptcies or withdrawn apps dated since 2026-10-25.

### Status changes to items already listed

- **SolarEdge Monitoring API V1**: retired at the start of November. Forum
  posts give 2026-11-01 (one quotes an API error reading "The V1 Monitoring
  API is retired on 2026-11-01") or 2026-11-03; no SolarEdge page was
  fetched. V2 uses OAuth through developer.solaredge.com. Home Assistant
  users report the cloud integration broken during the deprecation window,
  with local Modbus as the fallback (battery data reported missing on some
  sites) ([HA community](https://community.home-assistant.io/t/solaredge-api-v2-uses-oauth-old-api-will-be-turned-off-in-november/1026150),
  [HA community](https://community.home-assistant.io/t/solaredge-api-error/1028039)).
  This is why SolarEdge was specced this week.
- **Eargo / Lexie**: no new coverage after 2026-10-22. Whether the apps or
  the cloud actually went off is still *unverified*.
- **Samsung SmartThings API**: secondary coverage still says paid personal
  plans start in October 2026 ($4.99/month) and that Home Assistant's
  integration falls under them; no Samsung post confirming that billing
  started was found. Cloud only, so no spec.
- **SPAN**: nothing new beyond last week's entry.

## 2026-11-06 (research follow-up)

A review of the newly consolidated research packs against the merged catalogue.
Two uncovered read-only protocols were promoted, and one existing spec gained
substantial corrections. Every new or updated spec remains `testing: untested`;
upstream tests and public captures are not relabelled as hardware verification
by this project.

### Added this pass

| Spec | Origin | Notes |
|---|---|---|
| [Quicklynks BM2](../devices/quicklynks-bm2.md) | Two public BM2 clients, 2026-11-03 | Active FFF4 encrypted voltage/percentage/status notifications, enhanced and legacy advertisements, strict validation and staleness rules. History, configuration and BM6 are excluded. `tests/test_quicklynks_bm2_spec.py`. |
| [WaterRower ComModule / SmartRow](../devices/waterrower-smartrow.md) | FTMS profile + V3.10 capture-backed SmartRow follow-up | ComModule stays on standard FTMS. SmartRow gets its actual 0x1234 service, checksummed ASCII telemetry, session commands, keylock transform and 24-point raw force curve. The ComModule f364 extension and calibrated force/work units remain unresolved. `tests/test_waterrower_smartrow_spec.py`. |

### Existing-device corrections

- **Oral-B iO Smart Brush**: charger characteristics now live in the recovered
  `a0f03e00` service rather than the brush service. Added the captured native
  and 0x37 passthrough grammar, charger status bits, length-gated FF05,
  protocol-7/8 FF29 retained-session record, ServiceDataA/B and V008+
  SonosMetadata. Provisioning writes, protocol-6 FF29 and unresolved units stay
  open. Added the missing user guide and `tests/test_oral_b_io_smartbrush_spec.py`.

### Evaluated but not promoted yet

- **Big Ass Fans**: both legacy SenseME ASCII/UDP and newer clear-TCP
  SLIP/protobuf exist in the recovered app, but model/firmware selection needs
  hardware evidence. Do not send both protocols as a discovery probe.
- **Furbo**: ongoing control is authenticated TUTK P2P, not simply cloud-only,
  and some Furbo 2 units expose authenticated RTSP. An offline path using
  account-exported credentials is not yet established, nor is a current-model
  RTSP/ONVIF contract. A full local-control spec would overstate the evidence.
- **Ecowitt gateways**: four local HTTP reads are well supported, but several
  weather/rain/light field and unit mappings conflict between clients. A future
  spec should preserve raw IDs and units rather than inventing normalization.
- **Eye-Fi**: the consolidated receiver, credential and TAR findings improve
  the existing research trail, but hardware discovery/retry and reset-card
  provisioning still need validation. No outbound camera-client spec is added.

## 2026-11-08

### Added this week

Two *Do these next* picks and one candidate from the
[2026-10-25](#2026-10-25) sweep. Every spec is `testing: untested`; wire
facts from client code are `reported`.

| Spec | Source | Notes |
|---|---|---|
| [Yogasleep Dohm Connect](../devices/yogasleep-dohm-connect.md) | 2026-10-25 candidate | One vendor service (`00005600-d102-11e1-9b23-00025b005aa5`) with one write+notify characteristic. ASCII commands ending in `$`: device ID (`i$`, which every other command needs), power, speed 1–10, name, clock and the three schedule slots, with the reply grammar. Replies carry no request IDs, so a client reads back after writes. `t` and `I` are `hypothesis`, and `I` (change the ID) is `advanced`. One power switch entity. Upstream's example device ID is replaced with one derived from a documentation MAC. `tests/test_yogasleep_dohm_connect_spec.py`. |
| [Hasbro Furby Connect](../devices/hasbro-furby-connect.md) | #23 | Name-only advertisement, the vendor service `dab91435-…` with eight characteristics, and the Nordic legacy DFU service. Action addressing at four levels, antenna colour, eye backlight, mood meters, name, the sensor stream start/stop and the keep-quiet write every 3 s. The DLC upload is described as a procedure only; announce, delete and bootloader entry are `advanced`. No Hasbro content is reproduced. bluefluff and PyFluff agree, but PyFluff is a port of bluefluff, so that confirms transcription, not the wire. `tests/test_hasbro_furby_connect_spec.py`. |
| [Nissan Leaf Battery Data (ZE0 / AZE0 / ZE1)](../devices/nissan-leaf-obd2.md) | #24 | Strictly read-only. The battery controller on 0x79B→0x7BB plus VCM and meter, the ELM327 setup and flow-control commands the open client uses, ISO-TP reassembly, `21` group polls (01/02/04/06/61/62/83/84) and VCM/meter `22` reads. Group 01 has separate decode tables per generation, identified by reply length. A `safety_advisory` (caution) carries the sources' polling cautions (relay clicks with the car off; the battery controller drops overlapping requests). Writes such as fault clearing and the state-of-health reset are named by service only and left out. Several ZE0/AZE0 offsets are `hypothesis`. `tests/test_nissan_leaf_obd2_spec.py`. |

Schema gaps that came up, each in its spec's `remaining_unknowns` or
`protocol_details`: a BLE parameter cannot take its value from another
command's reply (Dohm's device ID), no ASCII-decimal number encoding for
templates (Dohm), no write-only light or number entity (Furby), one
characteristic carrying several reply types (Furby), and on the OBD side
1-byte group ids in `data_identifiers`, per-request ECU addressing,
multi-field response layouts and variant identification by reply length
(Leaf).

### New candidates

None worth a row this week. The searches turned up no new cloud shutdowns,
bankruptcies or withdrawn apps dated since 2026-11-01; Home Assistant 2026.11
(released 2026-11-04) moved HACS into a built-in Marketplace, which is not a
device change.

### Status changes to items already listed

- **Eargo / Lexie**: still no coverage confirming whether the apps or the
  cloud went off after 2026-10-22.
- **June Oven** and **Futurehome**: already logged; nothing new.

## 2026-11-15

### Added this week

Three *Do these next* picks. Every spec is `testing: untested`; wire facts
from open clients are `reported`.

| Spec | Source | Notes |
|---|---|---|
| [Slingbox](../devices/slingbox.md) | #25 | UDP 5004 discovery (product id, name, control port), the control connection's HTTP-style opening and its 32-byte binary header, TEA encryption under the fixed key then the 0xC6 session key, admin/guest login, input select (`advanced`), stream settings, IR button numbers, Pro-HD tuning, keep-alive and logout. How the video payload is decrypted (older boxes' ASF walk, the 350/500 HLS keys) is left out pending the DMCA §1201 review the backlog row asks for. The IR code database is not reproduced. Header and login layouts agree across Slinger, SlingboxLib and slingboxstream-py; the session-key rule is in two of them. `tests/test_slingbox_spec.py`. |
| [Anki Cozmo Robot](../devices/anki-cozmo.md) | #26 | Joining the robot's AP (passphrase shown on its face, never recorded), the 14-byte frame header, selective-repeat ARQ with cumulative acks, the start-up sequence and 0.5 s keep-alive, drive/turn and head/lift motion (`advanced` with `stop_all_motors` recovery), ordinary stop/cliff-stop enable, separate cliff-stop disable (`advanced`), volume, face image and audio structure, the 91-byte RobotState layout, and the firmware chunk transfer (`advanced`). From pycozmo (MIT); every example is rebuilt from invented values. `tests/test_anki_cozmo_spec.py`. |
| [Echelon Connect Bikes and Stride Treadmills](../devices/echelon-connect.md) | #21 | Pre-July-2025 firmware only; the spec says once that later firmware waits for a server challenge and that it does not apply there, and nothing more. Name-only operative activation with longest-prefix unsupported variants for Rogue ECHO_BIKE, Stride 4, rowers and the stair climber (the service UUID is documentary only), the `f0 type len payload sum8` frame, subscribe-then-query initialisation, bike cadence/resistance/elapsed time, treadmill speed/incline/heart rate. Treadmill speed, incline and start are `advanced`, under a `safety_advisory` (warning). Bike facts agree across QZ and Gymnasticon; treadmill facts are QZ only. `tests/test_echelon_connect_spec.py`. |

Slingbox and Cozmo join `ENTITYLESS_CONTROL_SURFACES`: both need a live
session (TEA keys, ARQ sequence numbers) that no generic renderer opens.

Schema gaps that came up, each in its spec's `protocol_details` or
`remaining_unknowns`: no variant match on a discovery reply's numeric
product id and no TEA-framed binary command body (Slingbox); no binary UDP
request template with typed holes, no session/ARQ layer around commands, no
byte offsets in `payload_formats`, and no `robot` taxonomy domain (Cozmo);
initialisation steps and characteristic commands that cannot be limited to
one variant, no "echo this notification back" acknowledgement, and one
`format_match` per characteristic (Echelon).

### New candidates

| Device | Why now | Local path | Notes |
|---|---|---|---|
| ecobee Switch+ (smart light switch with Alexa) | ecobee [announced](https://mobilesyrup.com/2026/11/11/ecobee-switch-end-smart-features-compensation/) on 2026-11-11 that the Switch+ loses app setup, control, configuration and Alexa on 2027-03-02; a factory reset after that date loses them too. Owners get a US$25 / C$35 gift card, claimable until 2027-06-30. | HomeKit (HAP), which ecobee says continues "as long as supported by Apple". | Pair it to Apple Home before 2027-03-02 and don't factory-reset it afterwards. HAP is a public protocol, so this is a link-don't-spec item unless a non-HAP local surface turns up ([HA community thread](https://community.home-assistant.io/t/ecobee-cancels-the-switch/1028738)). The repo only has `research-notes/ecobee-thermostat`. |

### Status changes to items already listed

- **Samsung SmartThings Tracker**: ended 2026-10-31; SmartTags moved to
  Samsung Find, so they are not orphaned and need no spec.
- **Fitbit Web API**: stopped 2026-11-02. That is a cloud API, not a device
  path, so nothing to add.
- **Eargo / Lexie**: still no coverage confirming the apps or cloud went
  off after 2026-10-22.

## 2026-11-22

### Added this week

One *Do these next* pick and two news picks. Every spec is
`testing: untested`; wire facts from open clients are `reported`.

| Spec | Source | Notes |
|---|---|---|
| [Fossil Hybrid HR / Gen 6 Hybrid](../devices/fossil-hybrid-hr.md) | #9 | Shared `3dda0001-…` scan service, so a client classifies the watch by firmware-revision prefix before writing. The key handshake (two 8-byte randoms under AES-128 with the owner's 16-byte watch key, which the owner exports from their own account; no account API), the file-handle layer (get/put/lookup/close/delete, 64-wrap packet sequence, CRC-32 and CRC-32C), AES-128-CTR encrypted files with the IV built from the randoms, and the operations they carry: time and settings, notifications, activity sync, button JSON, hands, find-my-watch, watch apps and the raw firmware put. `identify_only`. Gadgetbridge (AGPL, facts only) and Hybridge (MIT) agree on the crypto. `tests/test_fossil_hybrid_hr_spec.py`. |
| [BGH Smart Control](../devices/bgh-smart-control.md) | News (cloud closed 2025-12-31; local integrations now public) | Built-in-Wi-Fi BGH air conditioners and the HPA-4911 retrofit kit. Plain UDP: commands to 20910, replies and broadcasts on 20911, one 17-byte header, the 29-byte status report, 22 commands, and a climate entity. Setup-AP join, IR pairing and codec learning, with four unverified reset procedures. Three MIT clients agree on the core; their conflicts (SSID field width, fan auto value) are recorded. `tests/test_bgh_smart_control_spec.py`. |
| [Coway Airmega Wi-Fi Purifiers (local server)](../devices/coway-air-purifier-local.md) | News (coway-local, released 2026-11-11) | The setup message (over BLE or the unit's hotspot) tells the fan where to fetch its CA over plain HTTP, where to enrol, and which MQTT/TLS broker to use, so an owner-run server replaces Coway's cloud with no DNS tricks. Setup encryption (AES-256-CBC), the enrolment exchange, eight MQTT topics, settings and telemetry attributes, eight commands and eleven entities. The plain-HTTP CA fetch is a prose security note, not a `security_advisory`, because an advisory would hide the controls this route exists for. `tests/test_coway_air_purifier_local_spec.py`. |

Schema gaps that came up, each in its spec's `protocol_details` or
`remaining_unknowns`: multi-step session crypto, per-handle encryption and
"inside an authenticated session" commands (Fossil); UDP commands with no
`response` shape, replies on a different port, and fixed-width NUL-padded
strings (BGH); a device that is the MQTT *client* of an owner-run broker,
attribute keys containing a literal `.`, a hotspot whose setup channel is
raw TCP, and a non-standard BLE fragment header (Coway).

### New candidates

| Device | Why now | Local path | Notes |
|---|---|---|---|
| Haier air conditioners (SmartAir2) | A community [local integration](https://community.home-assistant.io/t/haier-air-conditioner-local-integration-no-cloud-smartair2/1017649) is now public. | LAN, no cloud | Not yet in the repo; a spec could follow the BGH pattern. |

### Status changes to items already listed

- **Google Nest app**: Google [announced](https://www.droid-life.com/2026/11/20/google-officially-killing-off-nest-app-and-google-assistant-on-home-devices/)
  on 2026-11-20 that the Nest app ends on 2027-01-25 and Google Assistant
  leaves non-Gemini speakers and displays on 2027-08-02. Devices move to the
  Google Home app, so nothing is orphaned yet; the existing
  Dropcam and Nest Protect research notes
  specs are unchanged.
- **Eargo / Lexie**: still no coverage confirming the apps or cloud went
  off after 2026-10-22.

## 2026-11-29

### Added this week

Two *Do these next* picks. Both specs are `testing: untested` and
`integration: identify_only`: every command rides an encrypted session a
generic renderer cannot open. Wire facts from open clients are `reported`.

| Spec | Source | Notes |
|---|---|---|
| [GE Cync / C by GE Bluetooth mesh](../devices/ge-cync-ble-mesh.md) | #13 | BLE mesh only; the Wi-Fi cloud-impersonation path stays open. The Telink mesh service and its four characteristics, the login that proves the mesh name and password with byte-reversed AES, the session key from both randoms, per-packet encryption with a nonce built from the connected node's address and a 2-byte CBC-MAC, the Cync opcodes (on/off, brightness, colour temperature, RGB, status query) and the `0xdc` status record. Mesh credentials are a one-time owner export; the spec says what is lost without it (a reset of every node). Crypto agrees across four codebases, two independent; the Cync opcodes rest on one lineage. The Telink layer is written generically, so AwoX and EGLO could reuse it. `tests/test_ge_cync_ble_mesh_spec.py`. |
| [EcoFlow Power Stations (BLE)](../devices/ecoflow-ble.md) | #14 | Advertisement and serial-prefix identification for RIVER/DELTA/DELTA Pro, the ECDH (secp160r1) handshake, AES-128-CBC frames with CRC-8 and CRC-16, the account-user-ID auth token (the owner's own ID, looked up once), V3 protobuf status fields and V2 heartbeat offsets, and output and charge-limit commands. AC output and power-off are `advanced` under a warning `safety_advisory`. The vendor key table is described by shape only and not reproduced. The archived main RE repo derived its schemas from the app, so fields are named by role. `tests/test_ecoflow_ble_spec.py`. |

Schema gaps that came up, each in its spec's `protocol_details` or
`remaining_unknowns`: no encryption algorithm for Telink's construction or
for AES-128-CBC, no `format_match` that applies after decryption, no way to
select one of several records in a notification by node address, and a new
`telink_mesh` handler name no consumer implements yet (Cync); no framing
scheme for a double frame, no CRC-16/ARC `auto` role, no protobuf field
numbers or varint/float types in `payload_formats`, and no serial-prefix to
model mapping in discovery (EcoFlow).

### New candidates

None worth a row this week. The searches turned up no new cloud shutdowns,
bankruptcies or withdrawn apps dated since 2026-11-22.

### Status changes to items already listed

- **Roku smart home**: Roku said on 2026-11-11 that it will wind down sales of
  its smart home hardware but keep supporting existing products and
  services, so nothing is orphaned. The repo already has the Roku ECP spec
  for its TVs and players.
- **Google Nest app**: still set to end on 2027-01-25, with devices moving to
  Google Home.
- **Eargo / Lexie**: still no coverage confirming the apps or cloud went
  off after 2026-10-22.

## 2026-12-06

### Added this week

Three *Graduate these research notes* picks and one news pick. All four are
`testing: untested`; wire facts from public clients and vendor documents are
`reported`.

| Spec | Source | Notes |
|---|---|---|
| [Neurio W1-HEM / Generac PWRview](../devices/neurio-w1-hem.md) | research note | Generac ended support on 2025-03-10. The one local read is a plain HTTP `GET /current-sample`: up to six logical channels and four CT ports, energy in watt-seconds. Entities bind only CT readings, because channel order depends on how the sensor was installed. Owner replies spell two fields differently from the vendor docs (`v_V`, `q_VAR`), so the spec reads the observed spelling first. Some firmware reportedly adds an HTTP Basic auth mode. `tests/test_neurio_w1_hem_spec.py`. |
| [HYDRAO smart shower heads](../devices/hydrao-smart-shower.md) | research note | Vendor in liquidation since 2026-06-02. Water-powered: it only advertises and accepts a plain connection while water runs. Volumes, temperature (raw ÷ 2 °C, from a client tested on an Aloe; the Wireshark dissector's ÷ 100 guess is recorded as a conflict), duration, and the 16-byte LED threshold table, written whole after a read. The OTA service is the CSR family, not Cypress as the note said. The "total" sums the last N showers and can go down. `tests/test_hydrao_smart_shower_spec.py`. |
| [Neato Botvac Connected / D3–D7](../devices/neato-botvac-d-series.md) | research note | Cloud shut down Q4 2025. `identify_only` and `bridge_hardware`: the main surface is the serial console (115200 8N1) through an ESP32 bridge on the debug header, or USB. D3–D7 cleaning commands need a per-robot key derived from the robot's MAC; test vectors use documentation MACs. Drive and motor commands are `advanced`; ordinary autonomous cleaning is not. The phone-direct HTTPS side is bounded to `GET /info` on 4443. Community server: [Vacuula](https://github.com/vacuula). `tests/test_neato_botvac_d_series_spec.py`. |
| [Crownstone smart plugs and built-ins](../devices/crownstone-ble.md) | news | Home Assistant 2026.12 (released 2026-12-02) removed its Crownstone integration because the Crownstone cloud has shut down; no shutdown date from Crownstone itself was found. The vendor published the BLE protocol under open licences. `identify_only`: service-data advertisements (plaintext in setup mode, AES-ECB in normal mode), the AES-128-CTR session under per-sphere keys, switch, dim and power/energy reads, local setup with owner-generated keys, and the power-on recovery reset that lets an owner without keys start over. Switching and destructive commands are `advanced` under a warning `safety_advisory`. `tests/test_crownstone_ble_spec.py`. |

Schema gaps that came up, each in its spec's `protocol_details` or
`remaining_unknowns`: no way to select an array element by a key's value in
`state_mapping` (Neurio); no read-modify-write flag on a command, and no
handle-to-UUID map with per-link confidence (HYDRAO); no text-protocol form for
`bus.messages` and no `uart` command transport (Neato); no way to say a 16-bit
UUID appears only as service data, no per-command access levels, and no
`switch` or `energy` domain in `category_hierarchy` (Crownstone).

### New candidates

| Device | Why now | Local path |
|---|---|---|
| AURALiC streamers (Aries, Altair, Vega, Polaris; G and S series) | The company ceased operations in late 2025. On 2026-11-24 its China arm confirmed that over-the-internet firmware updates are no longer available, and owners report device registration and activation no longer work. | UPnP/OpenHome renderer, Roon Ready and AirPlay keep playback working; a community project aims to add newer streaming services. A spec would document the LAN control surface its app used. *Unverified*: the dates rest on search snippets and forum threads. |
| Olisto | The consumer automation app shuts down on 2027-01-15. | App only, no hardware; listed so later sweeps do not rediscover it. |

### Status changes to items already listed

- **Neato**: now covered (above).
- **Google Nest app**: still set to end on 2027-01-25.
- **Samsung SmartThings**: reports say the Home Assistant SmartThings
  integration changes after 2026-12-15, with a paid tier; *unverified*. The
  repo already has the SmartThings Hub v2 spec.
- **Eargo / Lexie**: still no coverage confirming the apps or cloud went off.

## 2026-12-13

### Added this week

Three *Graduate these research notes* picks and the AURALiC candidate from
last week. All four are `testing: untested`; wire facts from open clients,
public service definitions and vendor manuals are `reported`.

| Spec | Source | Notes |
|---|---|---|
| [Parrot Zik / Zik 2.0 / Zik 3](../devices/parrot-zik.md) | research note | Parrot left consumer audio. A per-model vendor RFCOMM service found by SDP; each frame has a 3-byte header (big-endian whole-frame length, type byte), then a plain-text `GET /api/...?arg=` request; replies are XML. 44 commands; factory reset and firmware-upload start are `advanced`. Three independent open clients agree on the framing. Corrects the note's Zik 1 UUID, the flight-mode path and the `?arg=` parameter. iOS cannot open RFCOMM. `tests/test_parrot_zik_spec.py`. |
| [BowFlex SelectTech 560](../devices/bowflex-selecttech-560.md) | research note | BowFlex went through Chapter 11 in 2024 and the app is delisted. `identify_only`: the vendor service and its 13 characteristics, named by role, with sensor behaviour from the vendor manuals. No open client, capture or FCC filing was found, so formats and the challenge exchange stay unknown. The challenge characteristic's version-1 UUID dates from a year after the rest, so early sensors may lack it (inference). The weight selector is mechanical, so there is nothing to actuate. Only the 16-step units with the sensor assembly are covered; the current 560 manual describes a non-Bluetooth model. `tests/test_bowflex_selecttech_560_spec.py`. |
| [Jawbone Jambox / Big Jambox / Mini Jambox](../devices/jawbone-jambox.md) | research note | Jawbone was liquidated in 2017. `identify_only`: audio is ordinary A2DP/AVRCP/HFP; the companion app's control channel over SPP has a 6-byte header whose size byte counts 16-bit words. Command and result tables are recorded by role, but tag byte order, reply layout and payloads are unknown, so no command is sendable. The USB firmware path through the archived updater is a feature, with its warning that the Mac updater bricks a Mini. Corrects the note's tag start value (0xfeed). `tests/test_jawbone_jambox_spec.py`. |
| [AURALiC Lightning DS streamers](../devices/auralic-lightning-streamer.md) | 2026-12-06 candidate | AURALiC ceased trading in September 2025 ([StereoNET](https://stereonet.com/news/auralic-ceases-trading-effective-immediately)); on 2026-11-24 its China arm confirmed internet firmware updates are gone (single press source). SSDP discovery, OpenHome Product and Playlist (reported) and further services to probe, UPnP AV transport and rendering control, and bounded notes on the vendor app's extensions. Practical facts from an open bridge: the UPnP port changes every few minutes, so re-resolve by UDN; Roon cannot wake the units. Roon Ready keeps working. `tests/test_auralic_lightning_streamer_spec.py`. |

Schema gaps that came up, each in its spec's `protocol_details` or
`remaining_unknowns`: no XML/text response format for state, no envelope for a
binary header around a text body (the `body` field's own description cites the
Zik), no `variants` on commands, and no way to tell an unsolicited frame by its
XML root (Zik); no "unknown" for characteristic `properties` and no matcher
confidence in `identification` (BowFlex); no word-counted length in
`serial.framing` and no `unknown` correlation (Jambox); no SSDP SERVER field,
no entity state over SOAP with dynamic control URLs, and no audio domain in
`category_hierarchy` (AURALiC).

### New candidates

None worth a row this week. The searches turned up no new cloud shutdowns,
bankruptcies or withdrawn apps dated since 2026-12-06.

### Status changes to items already listed

- **Samsung SmartThings**: free API access for Home Assistant ends on
  2026-12-15, replaced by a paid subscription; the SmartThings app itself
  continues. The repo has the SmartThings Hub v2 spec for the local side.
- **Roku smart home**: a 2026-11-11 report says cameras and doorbells have no
  migration path once support ends; Roku has not given an end date.
- **Google Nest app**: still set to end on 2027-01-25.
- **Olisto**: still set to shut down on 2027-01-15.

## 2026-12-20

### Added this week

Four *Graduate these research notes* picks, added to the still-open
2026-12-13 PR. All four are `testing: untested`; wire facts from open clients
and vendor knowledge-base articles are `reported`.

| Spec | Source | Notes |
|---|---|---|
| [Netgear Meural Canvas I & II](../devices/meural-canvas.md) | research note | Netgear ended the line in 2024. An unauthenticated HTTP remote-control surface on port 80 under `/remote/`, with a `{"status","response"}` JSON envelope: identify and system reads, sleep and wake, backlight, navigation keys, orientation, gallery and item changes, and the postcard image upload (multipart part `photo`; `image/jpg` is rejected). Account-free setup through the frame's own access point is community-reported; the SD card is the confirmed cloud-free content path. The clock-set and Wi-Fi provisioning endpoints are `advanced`, the clock endpoint because a public teardown reports it as a command-execution path. Five independent open clients agree. `tests/test_meural_canvas_spec.py`. |
| [Samsung Wireless Audio Multiroom (WAM)](../devices/samsung-wam-multiroom.md) | research note | Discontinued 2014–2017. Unauthenticated HTTP on 55001: GETs to `/UIC` or `/CPM` carrying URL-encoded XML, with XML replies. 25 fixed commands (volume, mute, source, playback, now-playing, grouping name and ungroup); multi-speaker grouping is a template. Corrects the note: a held-open connection receives every reply and unsolicited events (not poll-only); the group command is `SetMultispkGroup`; no power-off command is known. Records the July 2023 boot loop caused by failing streaming-provider APIs. `tests/test_samsung_wam_multiroom_spec.py`. |
| [Green Mountain Grills Wi-Fi pellet grills](../devices/green-mountain-grills.md) | research note | Unauthenticated ASCII commands over UDP 8080: discovery, firmware query, status with byte maps for the 36- and 52-byte frames, grill and probe set points, power on, cold smoke and off. Power-on and set points are `advanced` under a warning `safety_advisory`; set points are clamped to 150–500 °F; power-off keeps the grill's fan cool-down, and the spec forbids interrupting it. Server Mode turns the LAN protocol off. Checked against 11 open clients; one conflicting byte layout is recorded as rejected. `tests/test_green_mountain_grills_spec.py`. |
| [Frontier Silicon FSAPI internet radios](../devices/frontier-silicon-fsapi.md) | research note | Millions of radios under dozens of brands. SSDP discovery, the `/device` base-URL lookup (port 80 or 2244), PIN 1234 and the single-session limit (a new session evicts the old holder with HTTP 404), GET/SET/LIST_GET_NEXT and notifications, the `fsapiResponse` XML, and a node table with enums for power, mode, volume, mute, playback, presets and device info. Mode numbers differ between models. `tests/test_frontier_silicon_fsapi_spec.py`. |

Schema gaps that came up, each in its spec's `protocol_details` or
`remaining_unknowns`: no JSON `options_source` and no `media_player` platform,
and no DHCP-hostname discovery type (Meural); no field for an HTTP query value
that is a percent-encoded document, no variable-length argument list, and no
push channel on a held-open HTTP connection (Samsung WAM); no plain-ASCII
`response_format`, no zero-padded text parameter, and no place for a
must-not-interrupt shutdown or state-gated commands (Green Mountain); no
option labels from a child element, no optional query parameter, no
base-path resolution, and no dynamic number maximum (FSAPI).

### New candidates

| Device | Why now | Local path |
|---|---|---|
| Older Samsung Wi-Fi air conditioners (non-SmartThings "Smart Appliance" models) | Samsung's Smart Appliance service reportedly ended on 2026-12-01, and owners report older units dropping off Wi-Fi afterwards. *Unverified*: from one GitHub issue quoting Samsung's notice. | The community `samsungrac` integration controls these units locally; a spec would document that local protocol. |

### Status changes to items already listed

- **Samsung SmartThings**: the free Home Assistant API path ended on
  2026-12-15; Home Assistant 2026.12 ships the paid-plan setup, and some
  countries have no paid option.
- **Google Nest app**: still set to end on 2027-01-25.
- **Olisto**: still set to shut down on 2027-01-15.

## 2026-12-25

### Added this week

All are `testing: untested`.

| Spec | Notes |
|---|---|
| [Bluetooth Mesh lights](../devices/bluetooth-mesh-light.md) | One spec for any brand on the Bluetooth SIG standard. Identify-only: control needs mesh setup, stored keys and encryption in the client. |
| [WaterRower S4/S5](../devices/waterrower-s4-s5.md) | The monitor's USB port. |
| [Peloton Bike PL-01](../devices/peloton-bike-pl01.md) | The original Bike's sensor cable, at about -6 V rather than TTL. |
| [Sensel Morph](../devices/sensel-morph.md) | Touches and pressure over USB. |
| [DENALI CANsmart / HEX ezCAN](../devices/denali-cansmart.md) | Motorcycle accessory controllers, read over USB HID. First logged here as a candidate with USB ID `0483:a00f` and undecoded Protocol Buffers messages. Both were wrong: the ID is `1c40:044a`, and Protocol Buffers are only used with the vendor's update server. |

## 2026-12-27

### Added this week

Three *Graduate these research notes* picks and last week's Samsung
candidate. All four are `testing: untested`; wire facts from open clients and
vendor manuals are `reported`.

| Spec | Source | Notes |
|---|---|---|
| [Daikin Wi-Fi adapters](../devices/daikin-wifi-adapters.md) | research note | `identify_only`. Classic adapters (BRP069A4x/B4x, BRP072A42/A43): unauthenticated `GET` with query on port 80, comma-separated `key=value` replies, UDP discovery on 30050 and mDNS, the control/sensor/energy endpoints and the mode, fan-rate and swing enums, with the read-modify-write rule. BRP072C (not BRP069C4x, as the note said) needs a key and a terminal UUID over HTTPS. Onecta-era BRP069C/BRP084 adapters have no local API below firmware 2.8.0, which adds a separate `/dsiot` JSON API. Every detail is tagged with the adapter families it applies to. `tests/test_daikin_wifi_adapters_spec.py`. |
| [Fujitsu FGLair Wi-Fi adapters](../devices/fujitsu-fglair.md) | research note | `identify_only`. Ayla LAN mode: the client registers with the module and runs its own HTTP server, which the module calls back; HMAC-SHA256 key derivation from the per-unit LAN key, AES-256-CBC with a chained IV, and HMAC-signed bodies. FGLair property names and codes for mode, set point, fan, swing and economy. The LAN key comes only from the cloud, so units whose key was never fetched need a replacement adapter. Corrects the note: its property list was HiSense's, and the module does not open the connection. `tests/test_fujitsu_fglair_spec.py`. |
| [Pentair ScreenLogic](../devices/pentair-screenlogic.md) | research note | UDP 1444 discovery, a connect string, then challenge and login (the local login does not check the password, correcting the note), an 8-byte little-endian header, and status, config, chlorinator, pump and IntelliChem reads. Circuit, heater, chlorinator and chemistry writes are `advanced` under a warning `safety_advisory` (dry-running pumps, scalding, overdosing). Entities are read-only, because the catalogue test forbids binding a temperature control to an advanced command. `tests/test_pentair_screenlogic_spec.py`. |
| [Samsung legacy Wi-Fi air conditioners](../devices/samsung-legacy-ac.md) | 2026-12-20 candidate | Samsung's own notice confirms all Smart Appliance services ended on 2026-12-01 and that the data is deleted; owners report units dropping off Wi-Fi from 2026-12-07 until their internet access is blocked. `identify_only`, in three generations: port 2878 with a `DRC` or `DPLUG` greeting, TLS 1.0 with a shared client certificate and line-delimited XML, and token issue by switching the unit on within about 30 seconds; and a later HTTPS REST API on 8888. The weak TLS and shared certificate are in a `security_advisory`; the certificate is described by role only. `tests/test_samsung_legacy_ac_spec.py`. |

Schema gaps that came up, each in its spec's `protocol_details` or
`remaining_unknowns`: no `key=value` text reply dialect, no per-variant
pairing or scheme, no `state:` source keyed by another parameter, and no hex
number inside a JSON body (Daikin); no place for a client that must run a
server the device calls back (Fujitsu); no length-prefixed TCP framing, no
fields after a counted array, and a conflict between the advanced-write rule
and the temperature-control rule for hazardous heaters (ScreenLogic); no
per-command port, no client-certificate or minimum-TLS field, no greeting
matcher, and no XML `reply_path` (Samsung).

### New candidates

None worth a row this week. The searches turned up no new cloud shutdowns,
bankruptcies or withdrawn apps dated since 2026-12-20.

### Status changes to items already listed

- **Google Nest app**: Google confirmed the Nest website and app close in
  January 2027 (2027-01-25 in earlier reports), with devices moving to
  Google Home.
- **Olisto**: still set to shut down on 2027-01-15.
