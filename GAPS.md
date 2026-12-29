# GAPS.md

This file has two parts. The first is a record of the ORIGINAL 27-target research
wave and what became of it. The second, "Discontinued products without a spec", lists
dead and dying products that nobody has documented well enough yet, with what is known
about finding and talking to them.

Neither is a live list of everything the catalogue is missing: the catalogue has many
times more specs than that wave produced, and per-spec gaps live in each spec's own
`evidence` and `remaining_unknowns` blocks, where the person who found them was standing.

## Remaining Gaps: 1

| Target | Status |
|--------|--------|
| **ifreqtech-speaker-mic** | No companion APK exists — BT Classic hardware bridge (HFP + likely SPP). Requires HCI snoop on physical device. RE blocked until hardware in hand. |

## Resolved: 27 of 27 original targets

| Target | Resolution |
|--------|-----------|
| switchbot-ble | YAML written |
| govee-h5075, h5080, h6001 | 3 YAMLs written |
| gerbing-thermogauge | 10 UUIDs from IL disassembly, YAML written |
| elk-bledom | YAML written |
| ibbq-meat-thermo | YAML written |
| itag-ble-tracker | YAML written |
| xiaomi-miflora | YAML written |
| xiaomi-lywsd03mmc | YAML written |
| xiaomi-mi-scale | YAML written |
| niimbot-d110 | YAML written |
| cat-printer | YAML written |
| fichero-d11 | YAML written |
| shining-glasses, shining-mask | 2 YAMLs written |
| spider-farmer-ggs | YAML written |
| hotwired-heated-gear | Full frame format (AA/CC), YAML written |
| etekcity-smart-scale | YAML written |
| iledcolor-led-panel | YAML written |
| ble-pulse-oximeter | YAML written |
| divoom-pixoo | 666-line spec, 17 pixel encodings, YAML written |
| bmw-motorcycle-motoscan | → obd2-bluetooth-adapter.yaml (OBD-II/CAN) |
| motorcycle-ground-effect-lighting | → split: proglow ✅, seeblue ✅, opt7=elk-bledom ✅, xkglow ✅ |
| roku-local-remote | → roku-ecp.yaml (protocol fully documented) |
| led-space | → led-space.yaml (third app on the LOY SPACE / popled.cn platform; Wi-Fi AP/UDP 9090 path documented from com.yj.led static analysis) |

## Resolved: m6-fitness-band (was "Uncertain")

RESOLVED 2026-07-31: the Veryfit 2.0 (`com.veryfit.multi`) app-to-device match was
positively REFUTED by the M6's own stock firmware dump (rbaron/m6-reveng) — no 0AF0
UUID exists anywhere in the 512 kB flash. The M6 is an LT716-platform device speaking
the FitPro protocol (NUS + 0xCD-framed commands + Telink OTA, advertised name "M6",
companion app `xfkj.fitpro`). `m6-fitness-band.yaml` was re-targeted accordingly and
keeps the Veryfit analysis only as a clearly-labeled mis-attribution note. See
`research/m6-fitness-band/CONFIRMATION.md` §C.

## Discontinued products without a spec

Added 2026-12-28 from a review of dead, dying and newly paywalled products. Products
whose protocol is public got a spec instead. "MAC block" is a range that the IEEE
registry gives to the maker, so it helps to find a device, but not every unit has to use
it. "Not recorded" means that this review found nothing about how the device shows up.

### Something is known

| Product | Status | How to find it | Known | Missing | Source |
|---------|--------|----------------|-------|---------|--------|
| **Ambi Climate 2** | Cloud closed 2024-03-31 | AMX beacon on UDP 9131. MAC block `DC:E5:33:1` | Calls `connect.ambiclimate.com:8866` (plain TCP) and `connect.smartambi.com:8867` (TLS), so a DNS answer can redirect it. Its infrared sender answers on TCP 4998 like a Global Caché iTach. An open server runs Daikin units | The messages on 8866 and 8867 in our own words, and codes for other makes | [Weerawit/ambiclimate](https://github.com/Weerawit/ambiclimate) |
| **Brilliant control panels** | SmartThings link paid since December 2026 | MAC block `7C:10:15`; Bluetooth company 2080 | A small program installed on each panel gives local control over MQTT | What the panel offers without that program | [joyfulhouse/brilliant-mqtt](https://github.com/joyfulhouse/brilliant-mqtt) |
| **Fisher-Price Deluxe Soother (DYW47)** | App and servers gone since August 2025 | BLE service `e2bcfff0-39b2-a193-c63c-8ef1bb786d55` | Hold on/off until the chime to pair; a session key is stored then. Works from Home Assistant with firmware v8 and v11 | The messages. They are in that project's `fp-soother-lib`, which was not read for this list. Compare them with our [Lumalou spec](device-specs/devices/fisher-price-lumalou.yaml) | [plasticrake/fp-smart-connect](https://github.com/plasticrake/fp-smart-connect) |
| **Fressnapf GPS tracker** | Ends 2027-12-31 | Cellular; made by Tractive | Another company, IT'S MY DOG, takes over the same trackers in its own paid app, so the server they call can be changed | How it is changed, and whether a server of your own would do | [Fressnapf](https://tracker.fressnapf.de/help-center/own/activation/servicedauer/), [IT'S MY DOG](https://www.itsmydog.com/fressnapf-tracker-umziehen/) |
| **Hive Nano 2 hub (HUB350), North America** | Service gone; it reinstalls itself and restarts every few minutes | Ethernet. Asks for an address as `alertmehub` | One owner put a cloud-free copy of its own system on it over the network, with nothing soldered. Its Zigbee and Z-Wave radios then work in Home Assistant over TCP. The Zigbee step cannot be undone | The steps in our own words. What the original firmware answers on the network | [Spinztech](https://spinztech.com/2026/11/25/hive-hub-without-the-cloud/) |
| **Kaiterra Laser Egg** | Ended 2022-08-20 | MAC block `88:C9:B3:D` (Origins Technology) | Later models speak Apple HomeKit (`_hap._tcp`); the first one does not | Whether a HomeKit model still pairs and reports. If it does, no spec is needed | [bfishadow/homebridge-laser-egg](https://github.com/bfishadow/homebridge-laser-egg), [ButterflyMX](https://butterflymx.com/blog/kaiterra-review/) |
| **Kohler RDC2 generators (OnCue Plus)** | App ended 2024-09-10 | Ethernet. The controller opens one TCP connection to Kohler | Readings travel as plain type-length-value records. A Raspberry Pi in the cable reads them, and keeps the generator talking when the cloud is away | Host name, port and record types in our own words | [andrewroydshayes/rdc-proxy](https://github.com/andrewroydshayes/rdc-proxy) |
| **Lenovo Mirage AR (Jedi Challenges)** | Apps withdrawn 2022-07-06 | USB HID `1f3b:1000`, or `1f3b:1001` in boot mode | Frame: `00 20`, command, sub-command, length, data, 16-bit sum | The lightsaber's Bluetooth messages | [Dia2809/Lenovo-Mirage-AR-HEADSET-Jedi-challenges-Headset](https://github.com/Dia2809/Lenovo-Mirage-AR-HEADSET-Jedi-challenges-Headset), [jichydev/Jedi-Challenges-Headset-SDK-Unity-2021-LTS](https://github.com/jichydev/Jedi-Challenges-Headset-SDK-Unity-2021-LTS) |
| **Norton Core router (517)** | Support ended 2022-04-15 | Wi-Fi router; not recorded | An OpenWrt port exists, last changed in 2021 | Whether the original firmware can be set up without the app | [EvilVarmilo/Norton-Core-517-OpenWRT](https://github.com/EvilVarmilo/Norton-Core-517-OpenWRT) |
| **Renault Zoe and Kangoo Z.E.** | Remote functions end with the plan | OBD-II port | Open Vehicle Monitoring System reads the battery and starts the heating | A spec for the car's CAN messages, next to our [Leaf one](device-specs/devices/nissan-leaf-obd2.yaml) | [openvehicles/Open-Vehicle-Monitoring-System-3](https://github.com/openvehicles/Open-Vehicle-Monitoring-System-3) |
| **Samsung Gear 360 (2017)** | Support ended August 2020 | Own hotspot: hold Menu, then press it again | Files on the memory card add a web page, telnet and raw photos | What the phone app sent, over Wi-Fi and Bluetooth | [greg-randall/gear360-raw](https://github.com/greg-randall/gear360-raw), [ottokiksmaler/gear360_modding](https://github.com/ottokiksmaler/gear360_modding) |
| **Sense energy monitor** | No longer sold; cloud still runs | MAC block `E8:36:1D` | Open programs keep a history, but read it from the cloud | Any local way to read it | [ChadOhman/sense-replacement](https://github.com/ChadOhman/sense-replacement) |
| **Smartfrog camera** | Off 2022-09-16 | A Zmodo ZH-IXU1D-MAC: HiSilicon Hi3518C, OV9712 sensor, 16 MB flash | OpenWrt ran on one in 2019 with working Wi-Fi, started over the serial port | Video, and a way in without opening the case | [cmarxmeier/smartfrog](https://github.com/cmarxmeier/smartfrog), [Canary](https://caughtby.canary.is/smartfrog-uk/) |
| **Tesvor X500, WeBack vacuums** | No new accounts since December 2026 | Wi-Fi module on a 4-wire cable inside | The module is an ESP8266 and can be reflashed over its cable. It talks to the robot at 115200 baud in frames that start with `AA` | The serial messages as a spec. How the original firmware finds its cloud | [21Suspect/tesvor-x500-local-control](https://github.com/21Suspect/tesvor-x500-local-control) |
| **Wemo NetCam HD+ (F7D7602v2)** | Camera service off since June 2020 | After reflashing: Wi-Fi `NetCam`, `192.168.1.1` | OpenWrt gives a plain 720p stream. The case has to be opened | What the original firmware answers on the network | [csev1755/openwrt-f7d7602v2](https://github.com/csev1755/openwrt-f7d7602v2) |

### No way in yet

| Product | Status | How to find it | Source |
|---------|--------|----------------|--------|
| **Acer Leap Ware watch** | Servers off without notice | BLE; not recorded | [Consumer Rights Wiki](https://consumerrights.wiki/w/Acer_Leap_Ware_smartwatch_bricked_by_discontinuation) |
| **Amazon Echo Connect** | Support ended 2024-02-29 | Wi-Fi; not recorded | [PCWorld](https://www.pcworld.com/article/2597897/12-killer-smart-home-gadgets-that-were-left-for-dead.html) |
| **Amazon Echo Look** | Camera and app off 2020-07-24 | Wi-Fi; not recorded | [PCWorld](https://www.pcworld.com/article/2597897/12-killer-smart-home-gadgets-that-were-left-for-dead.html) |
| **Bosch Spexor alarm** | Service ended July 2025 | Wi-Fi; not recorded. Old openHAB add-ons used the cloud | [Consumer Rights Wiki](https://consumerrights.wiki/w/Bosch_Spexor) |
| **Cox Homelife** | Ended 2026-10-22 | Many of its sensors are plain Zigbee and can join another hub | [My Utility Search](https://myutilitysearch.com/cox-homelife/) |
| **Enequi QuiPower Core** | Mostly locked without a plan | Bluetooth company 1786 | [Consumer Rights Wiki](https://consumerrights.wiki/w/Enequi_Core_Industry_subscription_lockout) |
| **Hive leak sensor, View cameras and HomeShield** | Off by August 2025 | Not recorded | [PCWorld](https://www.pcworld.com/article/2597897/12-killer-smart-home-gadgets-that-were-left-for-dead.html) |
| **Honeywell Home Smart Home Security kit** | Support ended 2024-10-31 | Wi-Fi; not recorded | [Resideo](https://www.honeywellhome.com/blogs/support/honeywell-home-security-kit-end-of-support) |
| **Honeywell Wi-Fi leak detectors, earlier generation** | Can no longer be set up; those already set up keep working | Wi-Fi; not recorded. An open integration reads them from the cloud | [Resideo](https://www.honeywellhome.com/blogs/support/honeywell-home-wifi-water-leak-detectors-end-of-support), [W0GER/ha-resideo-leak](https://github.com/W0GER/ha-resideo-leak) |
| **Insignia Connect (Best Buy)** | App and service off 2019-11-06 | Wi-Fi; not recorded | [Consumer Rights Wiki](https://consumerrights.wiki/w/Best_Buy_discontinuation_of_Insignia_Connect) |
| **Leeo Smart Alert** | Service closed November 2019 | BLE and Wi-Fi. MAC block `50:F4:3C` | [PIRG](https://pirg.org/edfund/resources/electronic-waste-graveyard/), [PCWorld](https://www.pcworld.com/article/2597897/12-killer-smart-home-gadgets-that-were-left-for-dead.html) |
| **Liebherr HNGRYnsite fridge camera** | App shut 2025-03-31 | Wi-Fi; not recorded | [Consumer Rights Wiki](https://consumerrights.wiki/w/HNGRY_app_shutdown_renders_HNGRYnsite_cameras_inoperable) |
| **Logitech Harmony Express** | Service ended September 2020 | Not recorded | [PIRG](https://pirg.org/edfund/resources/electronic-waste-graveyard/) |
| **Logitech POP button and bridge** | Off 2025-10-15 | HomeKit on the network (`_hap._tcp`). Home Assistant paired with it before the shutdown; try that first | [PCWorld](https://www.pcworld.com/article/2936545/logitechs-smart-home-graveyard-claims-another-victim.html), [Home Assistant forum](https://community.home-assistant.io/t/logitech-pop-integration/42740) |
| **Ngenic Tune thermostat** | Paid plan since April 2025 | Not recorded | [Consumer Rights Wiki](https://consumerrights.wiki/w/Ngenic_forces_subscription_on_previously_%22lifetime%22_Tune_customers) |
| **Pentair smart sump pump controllers** | Off 2026-03-31, by owners' reports | Wi-Fi; not recorded | [Home Assistant forum](https://community.home-assistant.io/t/952469) |
| **Roost leak and freeze detector** | Off July 2026 | Wi-Fi chip ATWINC1500. MAC block `4C:65:A8:3` | [Consumer Rights Wiki](https://consumerrights.wiki/w/Roost_Wi-Fi_Water_Leak_and_Freeze_Detector_shutdown), [Home Assistant forum](https://community.home-assistant.io/t/1003684) |
| **Skoda Citigo-e iV (Move&Fun app)** | App withdrawn 2025-01-01 | Bluetooth Classic; not recorded | [Consumer Rights Wiki](https://consumerrights.wiki/w/Skoda_Citigo_Move%26Fun_app_discontinuation) |
| **SmartThings Hub (1st generation) and ADT kit** | Support ended June 2021 | Ethernet. Zigbee and Z-Wave devices can join another hub | [PIRG](https://pirg.org/edfund/resources/electronic-waste-graveyard/), [PCWorld](https://www.pcworld.com/article/2597897/12-killer-smart-home-gadgets-that-were-left-for-dead.html) |
| **SmartThings Link for NVIDIA SHIELD** | Support ended June 2021 | USB radio. Owners found no driver in 2017 | [Home Assistant forum](https://community.home-assistant.io/t/28315) |
| **Spire Stone** | Support ended June 2020 | BLE; not recorded | [PIRG](https://pirg.org/edfund/resources/electronic-waste-graveyard/) |
| **Sure Petcare Animo GPS** | Support ended 2023-11-30 | Cellular; not recorded | [Sure Petcare](https://www.surepetcare.com/en-us/support/animo/animo-gps) |
| **Sutro pool monitor** | Servers off 2025-10-31 | A floating sensor and a Wi-Fi hub; not recorded | [Smart Home Workflow](https://www.smarthomeworkflow.com/guides/sutro-pool-monitor-shutdown) |
| **Testo Saveris 2 loggers** | Free cloud closed 2026-06-30 | Wi-Fi. MAC block `00:19:4A` | [Consumer Rights Wiki](https://consumerrights.wiki/w/Testo_disables_free_Saveris_Cloud_and_forces_paid_subscription_on_existing_customers) |
| **tiko heating control (France)** | Closed February 2026 | MAC block `AC:17:54` | [Kurrant](https://kurrant.com/kurrantly-news/engie-subsidiary-tiko-shuts-down-in-france-leaving-thousands-without-smart-heating-controls/) |

### What to write down if you own one

Ten minutes with a device that still turns on is worth more than a search. Leave serial
numbers, your network's name and the last half of every MAC address out.

- **Bluetooth**: scan while the device is in pairing mode. Note the name, the services and
  the manufacturer data. Then connect and note every service and characteristic with its
  properties.
- **Wi-Fi**: note the name of its set-up network and the address it uses there. On your own
  network, note the host name it gives the router, the open TCP ports, and which names it
  asks the DNS server for. Those names show whether a DNS redirect could replace the cloud.
- **App**: if it is still on a phone, record one session (Bluetooth log or packet capture)
  before it stops working, and keep the capture out of this repository.

Put the notes in `research-notes/`, and remove the row here once there is a note or a spec.

## Mobile handlers' schema asks (image-upload wave)

Recorded from the `SPEC-GAP` comments the mobile app's handlers carry in
`rust/src/protocol/`. Each marks a place where a handler had to hard-code a
value, tell two cases apart by command name, or parse a payload out of prose,
because the spec or schema gave it no field to read. These are spec/schema
asks, not protocol unknowns: the bytes are established downstream and work;
what is missing is a machine-readable home for them so a generic consumer
gets what this app had to special-case. Twelve asks across five handlers:

All twelve were closed on 2026-09-17 by declaring the facts (the specs and
schema now carry them; the handlers can resolve by key):

| Handler | Schema ask | Now declared as |
|---------|-----------|-----------------|
| cdbwsoft_ecb | `link_flag` vocabulary is undeclared — the handler carries the values inline. | `data_transfer_start.parameters.link_flag` `allowed: [0, 1]` with labels (magic-display). |
| cdbwsoft_ecb | WRITE2 and WRITE3 are distinguishable only by command name; wants a declared `channel_tag` to switch on. | `role: bulk` on WRITE2, `role: stream` on WRITE3, `role: command` on WRITE1 — a new optional characteristic key. |
| cat_printer | Command set is in prose only — there is no `commands:` block to bind. | `commands:` on 0xAE01 (cat-printer) and on 0xAE01/0xAE03 (cat-printer-mxw01), CRC via `auto: crc8`. |
| cat_printer | Energy byte order is unstated. | `set_energy.parameters.energy.endianness: little` (NaitLee; rbaron's big-endian noted in remaining_unknowns). |
| cat_printer | Payload values are unstated. | A3 → 0x00, BE → 0x01, A9 → 0x00, A4 → 50, precomputed in each command's `value`. |
| fichero_d11 | Command set is in prose, not a `commands:` block. | `commands:` on 0xFF02, aliased onto 0x2AF1. |
| fichero_d11 | Density vocabulary is not a field. | `features[image_upload].print_density` and `set_density.parameters.density` (`allowed`/`labels`). |
| fichero_d11 | Paper-type vocabulary is not a field. | `features[image_upload].paper_type` and `set_paper_type.parameters.paper_type`. |
| idotmatrix | The 4096-byte chunk payload is described in prose only. | `framing.max_chunk_size: 4096` on 0xFA02, and `upload_image_chunk`/`upload_gif_chunk` templates. |
| idotmatrix | Static-image header values (time/delay + speed) are unstated. | `display_seconds` and `material_type` parameters with defaults (0/12 image, 5/13 GIF). |
| ledbadge_bitmap | Slot-mode enumeration is not in the YAML. | `write_badge_data.parameters.mode` `allowed: [0..8]` with labels. |
| ledbadge_bitmap | The 8192-byte flash ceiling is not declared. | `features[image_upload].max_payload_bytes: 8192`. |

Still open from the same wave: a payload-length `auto` role (the cat
printer's variable-length 0xBF RLE row), nibble-packed parameters (the
badge's speed nibble shares a byte with `mode`), and a raw-byte-stream
transport arm for top-level `commands` (Brother's raster opcodes stay
`payload_hex` prose).

## November 17 LAN consumer handlers

The protocol documents are no longer missing, but four generic-consumer
integration gaps remain explicit. `tplink-tapo-klap` needs TDP plus cookie-bound
KLAP/RSA session handling, `meross-wifi-appliances` needs signed/Encrypt.Suite
handling, and `sonoff-ewelink-lan` needs stock TXT/AES/per-UIID dispatch.
`somfy-tahoma-developer-mode` needs bearer auth-scheme, vendor-CA, advanced
network-action, DELETE and named-cover-state handlers. All four are
`identify_only`, not fake plaintext-HTTP integrations. Per-protocol open
questions and hardware verification gaps remain in the specs rather than being
flattened into this file.
