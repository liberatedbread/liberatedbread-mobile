# Device Registry

A catalogue of IoT devices we've documented (or are documenting).

| Status | Meaning |
|--------|---------|
| Research | Initial investigation |
| In Progress | Actively reverse engineering |
| Spec Available | Validated spec published; not yet replayed against hardware |
| Complete | Protocol fully documented |

## Guides

- [LED Sign & Panel Design Apps](led-sign-apps.md) — which app designs content for which LED
  panel family, and how to triage an unknown sign.
- [WiFi Discovery](wifi-discovery.md) — finding devices already on the network
- [Wemo Setup, Factory Reset and Rebinding](wemo-setup.md) — the worked provisioning example
- [Frigidaire Local API Audit](frigidaire-local-api-audit.md) — why some devices cannot be rescued
- [June Oven LAN & IP Recon](june-oven-lan-recon.md) — the IP-level playbook for the oven's closed
  local surface: what it exposes on the network and what can be done with it
- [Initial Device Setup](../protocols/device-setup.md) — provisioning patterns across devices

## Devices

The **Setup** column records how a factory-fresh device is provisioned, and how
well that flow is understood. The full machine-readable version lives in each
spec's `device.setup` block; the patterns are explained in
[Initial Device Setup](../protocols/device-setup.md).

| Device | Protocol | Status | Setup | Manufacturer |
|--------|----------|--------|-------|-------------|
| [Ember Mug](ember-mug.md) | BLE | Complete | Pairing, and a claim if new or reset | Ember Technologies |
| [Bluetooth LED Name Badge](bluetooth-led-name-badge.md) | BLE | Complete | None needed | Generic (multiple vendors) |
| [iDotMatrix](idotmatrix.md) | BLE | Complete | None needed | Shenzhen Heaton Technology (iDotMatrix / LedHun) |
| [LEDs2RAVE4 / Lunchbox Dream LED](leds2rave4-lunchbox-led.md) | BLE | Minimally verified (SPOTLED) | None needed | LEDs2RAVE4 / Lunchbox Packs (SP107E / SP110E / SPOTLED) |
| [iLEDColor LED Matrix Panels](iledcolor-led-panel.md) | BLE | Minimally verified | None needed; optional app password | Shenzhen I-ledshow |
| [SPOTLED LED Panels](spotled-led-panel.md) | BLE | Minimally verified | None needed | Host No.4 Technology / generic OEM |
| [CoolLEDX / CoolLED1248 Signs](coolledx-led-sign.md) | BLE | In Progress | None needed | Juntong Technology |
| [Shining Mask](shining-mask.md) | BLE | Complete | None needed | Shenzhen Shining Bright Technology |
| [PAX Vape](pax-vape.md) | BLE | Complete | None needed | PAX Labs |
| [Shining Glasses](shining-glasses.md) | BLE | Complete | None needed | Shenzhen Shining Bright Technology |
| [Magic Display](magic-display.md) | BLE | Complete | None needed | tirohk / AiTURE |
| [Chef iQ Sense](chef-iq-sense.md) | BLE + Wi-Fi | Complete | BLE provisioning (medium) | Chefman / Chef iQ |
| [AUTOBABA LED Backpack](autobaba-led-backpack.md) | BLE + Wi-Fi | Minimally verified | None needed | LOY SPACE / popled.cn |
| [Nyan BT Image Controller](nyan-bt-image-controller.md) | BLE | Complete | None needed | NYAN GEAR / LOY SPACE |
| [LED space Wi-Fi LED Screen](led-space.md) | Wi-Fi (device AP) + BLE variant | Complete | None needed (device hosts its AP) | LOY SPACE / popled.cn |
| [SP105E Magic LED Controller](sp105e-magic-led.md) | BLE | Spec Available | None needed | Sperll-era OEM (BTF-LIGHTING, ALITOVE, …) |
| [BanlanX SP6xxE LED Controllers](banlanx-sp6xxe.md) | BLE | Spec Available | None needed | Sperll (BanlanX app) |
| [Casambi Evolution BLE networks (protocols 10–11)](casambi-evolution-ble.md) | BLE (ECDH/AES-CTR/CMAC mesh session) | Spec Available (untested) | Complete warm cache or authorized cloud provisioning (medium) | Casambi Technologies Oy |
| [Casambi Classic BLE networks (protocols 5–9)](casambi-classic-ble.md) | BLE (plaintext + CMAC full session) | Spec Available (untested) | Complete warm cache or authorized cloud provisioning (medium) | Casambi Technologies Oy |
| [Crownstone smart plugs and built-in switches](crownstone-ble.md) | BLE (AES-128-CTR session, per-sphere keys) | Identify-only (untested) | Local setup with owner-generated keys; keyless power-on recovery (medium) | Crownstone B.V. |
| [SP108E LED Shop WiFi Controller](led-shop-sp108e.md) | WiFi (device AP; TCP 8189) | Spec Available | Join device SoftAP (low) | Sperll-era OEM |
| [duoCo StripX / Lotus Lantern Pixel Strips](wl-smartled-pixel-strips.md) | BLE | Spec Available | None needed | fstart/easylink OEM (MELK/ELK) |
| [LotusLamp X (MELK/ELK/ELBU)](lotuslamp-x.md) | BLE | Spec Available | None needed | Shenzhen ELK |
| [iDeal LED Pixel Strings](ideal-led.md) | BLE | Spec Available | None needed | Heaton OEM |
| [Hello Fairy String/Curtain Lights](hello-fairy.md) | BLE | Spec Available | None needed | Avatar Controls (Lenze/ESP32/Bluetrum) |
| [CHEMION LED Glasses & Hat](chemion-glasses.md) | BLE | Spec Available | None needed | CHEMION (Funiot) |
| [Aurora LED Shoes](aurora-led-shoes.md) | BLE | Spec Available | None needed | HUIZHOU YONGHE (app by jtkj) |
| [EmazingLights Spectra Gloves](emazinglights-spectra.md) | BLE (hub → 2.4 GHz gloves) | Spec Available | Hub pairing mode (medium) | EmazingLights (app delisted) |
| [SugarFur Light DJ / Zengge LEDnetWF](sugarfur-lightdj.md) | BLE GATT | Spec Available (untested) | Direct connection; controller security unknown (low) | SugarFur / Zengge |
| [Ignis Pixel Flow Props](ignis-pixel.md) | BLE (+ nRF24 prop sync) | Spec Available | None needed | Ignis Pixel |
| [Astral Hoops Atomic V AF](astral-hoops.md) | BLE | Spec Available | None needed | Astral Hoops |
| [MoTool Slacker](motool-slacker.md) | BLE | In Progress | None needed | MoTool |
| [AdMore Light Bar Pro](admore-light-bar.md) | BLE | Complete | None needed | AdMore Lighting Inc. |
| [ProGlow Motorcycle LED](proglow-motorcycle-led.md) | BLE | Spec Available | None needed | ProGlow |
| [SeeBlue Motorcycle LED](seeblue-motorcycle-led.md) | BLE | Spec Available | None needed | SeeBlue |
| [SmartDawn Smart Lights](smartdawn-smart-lights.md) | BLE (Wi-Fi variants) | In Progress | None needed | Hangzhou Daniao / SmartDawn |
| [BlissLights Sky Lite 2.0 (legacy Telink)](blisslights-sky-lite-2.md) | BLE (encrypted Telink mesh) | Identify-only (untested) | Factory/current mesh credentials or local QR; re-provisioning replaces membership (medium) | BlissLights |
| [BlissLights Sky Lite Evolve (exact product)](blisslights-sky-lite-evolve.md) | WiFi (Tuya LAN 3.5) | Identify-only (untested) | BlissHome + owner device ID/local-key/IP export (medium) | BlissLights |
| [EcoTech Marine Mobius / Radion G6](ecotech-mobius.md) | BLE + existing Thread mesh relay | Identify-only (untested) | Direct BLE none; existing tank for group/relay (medium) | EcoTech Marine |
| [KingSmith WalkingPad](kingsmith-walkingpad.md) | BLE | Complete | None needed | KingSmith Fitness (Xiaomi ecosystem) |
| [UREVO Walking Pad](urevo-walking-pad.md) | BLE | In Progress | None needed | UREVO |
| [Kwikset Kevo](kwikset-kevo.md) | BLE (lock is central) | In Progress | BLE tap-to-enroll (low) | Kwikset / ASSA ABLOY (UniKey) |
| [Schlage Smart Locks](schlage-smart-locks.md) | BLE (uWeave; WiFi is cloud-relay only) | Complete | BLE SPAKE2 pairing, printed programming code (medium) | Schlage / Allegion |
| [Inkbird IBS-TH1/TH2 Hygrometer](inkbird-ibs-th.md) | BLE | Complete | None needed | Inkbird |
| [ThermoPro TP357-family Hygrometers](thermopro-tp357.md) | BLE | Complete | None needed | ThermoPro (Adsmart) |
| [Omron BLE Blood Pressure Monitors](omron-connect.md) | BLE | Complete | BLE button pairing + client key (high) | Omron Healthcare |
| [Aranet4 CO2 Sensor](aranet4.md) | BLE | Complete | None needed (broadcast); bonding for history (high) | SAF Tehnika JSC |
| [Bluetti Power Station](bluetti-power-station.md) | BLE | Complete | None needed | Bluetti (Shenzhen Poweroak) |
| [Marstek Venus E V2 / V3](marstek-venus-e.md) | BLE (read-only normal commands) | Identify-only (untested) | V2 direct BLE; dedicated versioned parser; V3 unproven (medium) | Marstek Energy |
| [Johnson JLX LDM330/LDM130 Laser Distance Meters](jlx-laser-distance-meter.md) | BLE | Minimally verified (LDM330) | None needed (medium) | Johnson Level & Tool (Precaster Enterprises OEM) |
| [Bosch GLM Laser Distance Meters](bosch-glm-rangefinder.md) | BLE | Spec Available (untested) | None needed (medium) | Bosch |
| [Leica DISTO D1 / D110 Laser Distance Meters](leica-disto-d1.md) | BLE | Spec Available (untested) | None needed (medium) | Leica Geosystems |
| [Amazon Cloud Cam](amazon-cloud-cam.md) | BLE (setup only) | Spec Available (untested, no video) | Wi-Fi over Bluetooth (low) | Amazon |
| [Belkin Wemo Smart Devices](wemo-devices.md) | WiFi | In Progress | [SoftAP + SOAP](wemo-setup.md) (medium) | Belkin |
| [Anki Vector Robot](vector-robot.md) | WiFi + BLE | Research | BLE provisioning (high) | Anki / Digital Dream Labs |
| [Matic Robot (4MA0001)](matic-robot.md) | WiFi (Hermes gRPC/TLS) + BLE enrollment | Identify-only (untested) | Local-adapter passkey enrollment (high); factory-fresh Wi-Fi onboarding not reconstructed | Matic Robots |
| [Frigidaire Portable AC](frigidaire-portable-ac.md) | WiFi | Spec Available | Cloud account only (low) | Frigidaire (Electrolux) |
| [Frigidaire Window AC](frigidaire-window-ac.md) | WiFi | Spec Available | Cloud account only (low) | Frigidaire (Electrolux) |
| [Frigidaire Connected ACs](frigidaire-ac.md) | WiFi | Research | Cloud account only (low) | Frigidaire (Electrolux) |
| [Roku External Control Protocol](roku-ecp.md) | WiFi | Complete | On-device UI (high) | Roku / TCL |
| [Android TV / Google TV Remote](android-tv-remote.md) | WiFi | Spec Available | On-TV pairing code (medium) | Google / various |
| [Hisense VIDAA TVs](hisense-vidaa.md) | WiFi | Spec Available | On-TV PIN + mTLS cert (low) | Hisense |
| [LG webOS TVs](lg-webos.md) | WiFi | Spec Available | On-TV accept prompt (high) | LG |
| [Panasonic Viera TVs](panasonic-viera.md) | WiFi | Spec Available | None (pre-2019) / on-TV PIN (medium) | Panasonic |
| [Philips JointSPACE TVs](philips-jointspace.md) | WiFi | Spec Available | None (pre-2016) / on-TV PIN (medium) | TP Vision / Philips |
| [Samsung Tizen TVs](samsung-tizen-tv.md) | WiFi | Spec Available | On-TV allow prompt (high) | Samsung |
| [Sony Bravia TVs](sony-bravia.md) | WiFi | Spec Available | PSK or on-TV PIN (medium) | Sony |
| [Vizio SmartCast TVs](vizio-smartcast.md) | WiFi | Spec Available | On-TV PIN pairing (medium) | Vizio |
| [Denon AVR-S720W](denon-avr-s720w.md) | WiFi (HTTP `/goform/` + ASCII on 23 + UPnP) | Spec Available | On-receiver menu / Ethernet (medium) | Denon |
| [Bluetooth Mesh lights, any brand](bluetooth-mesh-light.md) | BLE (Bluetooth SIG Mesh) | Identify-only (untested; needs a client with mesh setup and encryption) | Add to a mesh; the client makes the keys (medium) | Various (standard) |
| [Philips Hue Bridge](hue-bridge.md) | WiFi | Complete | Wired + link button (high) | Signify / Philips Hue |
| [Philips Hue Lights (Bluetooth)](philips-hue-bluetooth.md) | BLE | Spec Available | Bond after a power cycle (medium) | Signify / Philips Hue |
| [Enphase Envoy](enphase-envoy.md) | WiFi | Complete | Wired / SoftAP (low) | Enphase Energy |
| [HomeWizard P1 Meter](homewizard-p1-meter.md) | WiFi (HTTP v1 / HTTPS v2) | Spec Available (untested) | App + v1 toggle or v2 button token (medium) | HomeWizard |
| [HomeWizard Energy Socket](homewizard-energy-socket.md) | WiFi (HTTP v1, GET-only) | Spec Available (untested) | App + Local API toggle (medium) | HomeWizard |
| [Neurio W1-HEM / Generac PWRview Home Energy Monitor](neurio-w1-hem.md) | WiFi (HTTP) | Spec Available (untested) | Already-networked: none; new setup over the sensor's own network (low) | Neurio / Generac |
| [Dyson Air Purifier](dyson-air-purifier.md) | WiFi | Complete | SoftAP, sticker creds (medium) | Dyson |
| [iRobot Roomba (Wi-Fi models)](irobot-roomba.md) | WiFi (MQTT over TLS 8883) | Complete | Button-press or account credential extraction (medium) | iRobot / Picea Robotics |
| [iRobot Roomba V4 (2025 line: 105, 205, 405, 505, 705 and others)](irobot-roomba-v4.md) | Cloud MQTT custom authorizer; local MQTT on the Max 705 Vac | Identify-only (capture-verified) | Gigya + /v2/login + short-lived IoT credentials (medium) | iRobot / Picea Robotics |
| [Neato Botvac Connected / D3–D7](neato-botvac-d-series.md) | UART (serial console 115200) + HTTPS 4443 (info only) | Spec Available (untested, needs bridge) | ESP32 bridge on debug header or USB (medium) | Neato Robotics / Vorwerk |
| [LIFX Z](lifx-z.md) | WiFi | Complete | SoftAP, uncaptured (low) | LIFX |
| [Lutron Caseta Smart Bridge 2](lutron-caseta-smart-bridge.md) | WiFi | In Progress | Wired + cert pairing (medium) | Lutron |
| [TP-Link Kasa Smart Plug](tplink-kasa.md) | WiFi (JSON over TCP 9999) | Complete | SoftAP, uncaptured (low) | TP-Link |
| [TP-Link Tapo / KLAP-era plugs](tplink-tapo-klap.md) | WiFi (TDP + encrypted HTTP) | Identify-only (untested) | Bound account credential (medium) | TP-Link |
| [Meross plugs, switches and MSG100](meross-wifi-appliances.md) | WiFi (signed/encrypted `/config`) | Identify-only (untested) | Stock or owner-provisioned key (medium) | Meross |
| [Sonoff / eWeLink LAN relays](sonoff-ewelink-lan.md) | WiFi (mDNS + `/zeroconf/*`) | Identify-only (untested) | Stock devicekey or documented DIY (medium) | ITEAD / Sonoff |
| [Somfy TaHoma Developer Mode](somfy-tahoma-developer-mode.md) | LAN (bearer HTTPS 8443) | Identify-only (untested) | App Developer Mode + owner token (medium) | Somfy |
| [Rachio Controller](rachio-controller.md) | WiFi | Research | Uncaptured (low) | Rachio |
| [Snapmaker U1 3D Printer](snapmaker-u1.md) | WiFi | Complete | None needed (Moonraker) | Snapmaker |
| [xTool O1 Omni (DT002)](xtool-o1-omni.md) | WiFi (encrypted discovery + WS-V2) | Identify-only (untested) | Local WS-V2 parity + physical button confirmation (medium) | xTool / Makeblock |
| [PurpleAir Air Quality Sensor](purpleair-sensor.md) | WiFi | Complete | None needed | PurpleAir |
| [Awair Local API (Element / 2nd Edition / Omni / Surface Mount)](awair-local.md) | WiFi (read-only HTTP) | Identify-only (untested) | App provisioning; consumer Local API activation (medium) | Awair |
| [UniFi Protect Camera](unifi-protect-camera.md) | WiFi | Complete | Enable RTSP in Protect | Ubiquiti |
| [Ubiquiti UniFi Device](ubiquiti-unifi-device.md) | UDP 10001 | Complete (identify-only) | None needed | Ubiquiti |
| [MikroTik RouterOS Device](mikrotik-routeros.md) | MNDP | Complete (identify-only) | None needed | MikroTik |
| [NETGEAR Orbi RBR20 (2.7.6.6)](netgear-orbi-rbr20.md) | LAN HTTP + HTTPS SOAP | Identify-only (untested) | Existing router + local admin login (reported) | NETGEAR |
| [Firewalla Gold / Gold Plus / Gold SE / Purple Local Runtime](firewalla-local-runtime.md) | LAN (encrypted HTTP 8833) | Identify-only (untested) | Existing cloud-assisted pairing + six-field owner bundle (medium) | Firewalla |
| [Synology DiskStation NAS](synology-diskstation.md) | findhostd (UDP 9999) | Identify-only (untested) | None needed | Synology |
| [IPP Network Printer](ipp-network-printer.md) | mDNS / DNS-SD + IPP | Status only (untested) | None needed | Various (IPP/AirPrint) |
| [Android Wireless-ADB Device](android-adb-wireless.md) | mDNS / DNS-SD | Identify-only (untested) | None needed | Various (Android 11+) |
| [Chamberlain Garage Opener (Security+)](chamberlain-garage-opener-secplus.md) | UART | Complete (needs bridge) | ratgdo/Konnected bridge | Chamberlain |
| [ratgdo Garage-Door Controller](ratgdo.md) | WiFi (ESPHome) | Complete (untested) | Flash + wire to opener | ratgdo / Konnected |
| [ESPHome Node (generic)](esphome-device.md) | WiFi (ESPHome REST/SSE + native API) | Complete (untested) | Owner-flashed; captive portal / Improv (medium) | Various (ESPHome open firmware) |
| [SmartThings Hub v2](smartthings-hub-v2.md) | WiFi | Research | Wired + cloud account (low) | Samsung SmartThings |
| [devolo Home Control](devolo-home-control.md) | Z-Wave | Spec Available | Exclude/re-include to any Z-Wave controller (medium) | devolo AG |
| [OBD-II Bluetooth Adapters](obd2-bluetooth-adapter.md) | BLE + Bluetooth Classic | Complete | Pairing (medium) | Generic / ScanTool / Vgate |
| [OBDLink MX+](obdlink-mx-plus.md) | Bluetooth Classic | In Progress | Button pairing (medium) | OBD Solutions / ScanTool |
| [RaceChrono DIY GPS and CAN Devices](racechrono-ble-diy.md) | BLE | Spec Available (untested) | None needed (medium) | Home-built |
| [Quin / Daviky Smart Pill Boxes](quin-pillcalendar.md) | Bluetooth Classic SPP (BLE discovery) | Mostly verified (A170) | None needed; wake box (medium) | ZHUHAI QUIN TECHNOLOGY / Daviky |
| [Quin / Daviky A-1281 Pill Dispenser](quin-a1281.md) | Bluetooth Classic SPP (BLE discovery) | Spec Available | None needed; wake it (medium) | ZHUHAI QUIN TECHNOLOGY / Daviky |
| [Triumph Tiger 900](triumph-tiger-900.md) | OBD-II (CAN) | In Progress | None needed | Triumph Motorcycles |
| [BMW Motorcycle Diagnostics](bmw-motorcycle-diagnostics.md) | OBD-II (BMW D-CAN) | In Progress | None needed | BMW Motorrad |
| [Nissan Leaf Battery Data (ZE0 / AZE0 / ZE1)](nissan-leaf-obd2.md) | OBD-II (CAN, via BLE ELM327) | In Progress | Plug in an adapter (read-only) | Nissan (NissanConnect EV ended UK/EU 2026-03-30) |
| [Fardriver ND-series Motor Controller](fardriver-controller.md) | BLE | Research | None needed | Nanjing Fardriver |
| [Bafang BBS02 Mid-Drive](bafang-bbs02.md) | UART (BLE via bridge) | Research | None needed | Bafang |
| [Tongsheng TSDZ2 Mid-Drive](tsdz2-tongsheng.md) | UART (9600 baud) | Research | None needed | Tongsheng |
| [Bosch Performance Line CX Gen4](bosch-ebike-cx-gen4.md) | CAN | Research | None needed | Bosch eBike Systems |
| [NIU Electric Scooter](niu-escooter.md) | Cloud HTTP + BLE | Research | Cloud account only (low) | Niu Technologies |
| [WLED Addressable LED Controller](wled-controller.md) | WiFi | Complete | SoftAP portal (medium) | WLED project (open firmware) |
| [Rabbit Air Purifiers](rabbit-air-purifier.md) | WiFi (UDP 9009) | Complete | BLE-assisted / SoftAP via vendor app (medium) | Rabbit Air (vendor publishes the LAN library) |
| [Beurer BM69 / Series 800 Blood Pressure Monitor](beurer-bm69-blood-pressure.md) | BLE (standard BP profile) | Spec Available | Not known if it bonds (low) | Beurer |
| [Beurer PO60 Pulse Oximeter](beurer-po60-pulse-oximeter.md) | BLE | Spec Available | BLE passkey bonding (medium) | Beurer |
| [Beurer Premium 800 (BM92) Blood Pressure Monitor](beurer-series800-blood-pressure.md) | BLE (standard BP profile) | Spec Available | Not known if it bonds (low) | Beurer |
| [FOREO Peach 2 IPL](foreo-peach-2.md) | BLE | Minimally verified (replay; unlock untested) | None — offline MAC-derived unlock (reported); Pro is app-gated only | FOREO |
| [Braun Skin i-expert (PL7xxx) IPL](braun-silk-expert-pro5.md) | BLE | Spec Available | BLE bonding (medium) | Braun / P&G |
| [Silk'n Infinity / Silk'n 7 IPL](silkn-infinity.md) | BLE | Spec Available | None needed | Silk'n (Home Skinovations) |
| [Hyperice Hypervolt Plus](hyperice-hypervolt-plus.md) | BLE | Spec Available | None needed | Hyperice |
| [BIO-key TouchLock Fingerprint Locks](biokey-touchlock-fingerprint-lock.md) | BLE | Spec Available | BLE enrollment (medium) | BIO-key / Champion OEM |
| [Safetech Quicklock Padlock](safetech-smart-padlock.md) | BLE | Spec Available | Static password (low) | Safetech (defunct) / Itonsoft OEM |
| [TIRO LED Helmet Display](led-helmet-display.md) | BLE | Spec Available | None needed | TIRO / Heaton |
| [Yeelight Cube Lamp](yeelight-cube-lamp.md) | WiFi (LAN TCP 55443) + Matter | Spec Available | App / Matter commissioning (medium) | Yeelight (Yeelink) |
| [Tuya Wi-Fi Gas Sensor (rqbj family)](tuya-wifi-gas-sensor.md) | WiFi (Tuya LAN TCP 6668) | Spec Available | Tuya pairing + local-key extraction (medium) | Tuya OEM |
| [June Oven (stock firmware)](june-oven.md) | WiFi (stock: cloud-only) | Research | Cloud account — shutdown 2026-09-22 (low) | June Life / Weber |
| [June Oven — Project July (second gen)](june-oven-project-july.md) | WiFi (documented local HTTPS/HTTP + signed WebSocket) | Identify only (untested; signed cook backlog) | July 0.9.1 USB/APX installer + local PIN (medium) | June Life / Project July |
| [Brava Oven](brava-oven.md) | WiFi (app control is cloud-only) | Research | Cloud account — vendor defunct, cloud zombie (low) | Brava / Middleby |
| [Green Mountain Grills Wi-Fi Pellet Grills](green-mountain-grills.md) | WiFi (UDP 8080) | Spec Available (untested) | Vendor app Wi-Fi mode, Server Mode off (low) | Green Mountain Grills |
| [iPixel Color LED Panels](ipixel-color-led-panel.md) | BLE | Spec Available | None needed | TIRO / Heaton (JTPD-03-011, HCZ-001/002 SKUs) |
| [XYAO LED Matrix](xyao-led-matrix.md) | BLE | Research (untested; handshake unsolved) | None needed; recorded handshake (medium) | Unconfirmed; likely GuangDong Xingyao Photoelectric Technology (XYAO LED app) |
| [Triones / HappyLighting LED Strips](qh-happylighting-led-strips.md) | BLE | Spec Available | None needed | Qianghe (QHM) |
| [Tuya Bluetooth Soil Tester](tuya-bt-soil-tester.md) | BLE (encrypted GATT) | Spec Available | Tuya pairing + local key (medium) | Tuya OEM (HaiHao SGS01) |
| [Adaprox Fingerbot / Fingerbot Plus](adaprox-fingerbot.md) | BLE (Tuya v3 encrypted GATT) | Identify-only (untested) | Vendor binding + local key; attended actuation only (medium) | Adaprox |
| [Zigbee Soil Tester (TS0601 family)](zigbee-soil-tester.md) | Zigbee | Spec Available | Any Zigbee coordinator — Z2M native (low) | Tuya OEM (GIEX/HOBEIAN/COOLO) |
| [Hti HT-W01 Thermal Imager (listed as Vevor VT256)](vevor-vt256-thermal-imager.md) | WiFi (device AP; RTSP + TCP 8080) | Spec Available | Join device AP (low) | Vevor / Hti-Xintai HT-W01 |
| [Flowtoys Props (Connect bridge)](flowtoys-props.md) | BLE + WiFi-OSC bridge → nRF24 RF | Spec Available | None needed (bridge) | Flowtoys (open-source bridge firmware) |
| [Enphase IQ Battery / Enpower BLE](enphase-iqbattery-ble.md) | BLE (Digi XBee 3 service) | Discovery + status reads | SRP-6a unlock (medium) | Enphase Energy |
| [LimitlessLED / Mi-Light WiFi Bridge](limitlessled-milight-bridge.md) | WiFi (UDP 8899 / 48899) | Spec Available | None needed | LimitlessLED / Mi-Light (High-Flying module) |
| [Brother QL-1110NWB Label Printer](brother-ql-1110nwb.md) | WiFi (TCP 9100) + BT Classic SPP | Spec Available | On-device pairing (low) | Brother |
| [MXW01 Cat Printer](cat-printer-mxw01.md) | BLE | Spec Available | None needed | Generic (MXW01 family) |
| [Xiaomi Mi Scale S400](xiaomi-mi-scale-s400.md) | BLE (MiBeacon, encrypted) | Spec Available | Cloud bindkey extraction (medium) | Xiaomi / Yunmai |
| [Veryfit 2.0 Fitness Bands](veryfit-2-fitness-band.md) | BLE | Spec Available | None needed | ID107 / Veryfit OEM |
| [Govee H6001 Smart Bulb](govee-h6001-bulb.md) | BLE | Spec Available | None needed | Govee (Shenzhen Intellirocks) |
| [Govee H5080 Smart Plug](govee-h5080-plug.md) | BLE (+ Wi-Fi variants) | Spec Available | None needed (button-gated BLE auth key) | Govee (Shenzhen Intellirocks) |
| [Govee H5075 Thermometer/Hygrometer](govee-h5075-thermo.md) | BLE | Complete | None needed | Govee (Shenzhen Intellirocks) |
| [Govee H6101/H6104 TV Backlight](govee-h6101-backlight.md) | BLE | Spec Available | None needed | Govee (Shenzhen Intellirocks) |
| [Govee RGB Lights (classic)](govee-rgb-light.md) | BLE (+ Wi-Fi variants) | Spec Available | None needed | Govee (Shenzhen Intellirocks) |
| [Govee RGBIC / DreamColor Lights](govee-rgbic-light.md) | BLE (+ Wi-Fi variants) | Spec Available | None needed | Govee (Shenzhen Intellirocks) |
| [Logitech Squeezebox (SlimProto)](squeezebox-slimproto.md) | WiFi (TCP 3483/9000) | Spec Available | On-device, server-based | Slim Devices / Logitech |
| [Bose SoundTouch Speakers](bose-soundtouch.md) | WiFi (HTTP 8090) | Spec Available | App/wired (local since 2026) | Bose |
| [AURALiC Lightning DS Streamers](auralic-lightning-streamer.md) | WiFi (SSDP + UPnP SOAP: OpenHome + UPnP AV) | Spec Available (untested) | Ethernet / front panel / setup hotspot (low) | AURALiC (ceased trading 2025-09; OTA updates ended 2026-11-24) |
| [Frontier Silicon FSAPI Internet Radios](frontier-silicon-fsapi.md) | WiFi (SSDP + HTTP/XML FSAPI, port 80 or 2244; PIN 1234) | Spec Available (untested) | On-radio network wizard / Ethernet / UNDOK app (medium) | Frontier Smart modules; Hama, TechniSat, Roberts, Revo, Medion, SilverCrest, Teufel, Como Audio and more |
| [Samsung Wireless Audio Multiroom (WAM)](samsung-wam-multiroom.md) | WiFi (HTTP 55001 UIC/CPM XML-in-query + push stream; SSDP) | Spec Available (untested) | Setup button + vendor app / Ethernet (low) | Samsung (line discontinued ~2017; Multiroom app still listed, updated January 2026) |
| [Logitech Harmony Hub](logitech-harmony-hub.md) | WiFi (WS 8088) | Spec Available | App config, then local (medium) | Logitech |
| [Google Chromecast (CASTv2)](chromecast-castv2.md) | WiFi (TLS 8009) | Spec Available | Google Home app (low) | Google |
| [Magic Home / Zengge LED](magic-home-zengge-wifi.md) | WiFi (TCP 5577) | Spec Available | SoftAP + UDP 48899 (low) | Zengge |
| [WiZ Wi-Fi Lights](wiz-wifi-light.md) | WiFi (UDP 38899) | Spec Available | App onboarding (low) | WiZ (Signify) |
| [Twinkly Smart Lights](twinkly-lights.md) | WiFi (HTTP 80 + UDP 7777) | Spec Available | SoftAP / app (low) | Ledworks (Twinkly) |
| [Elgato Key Light classic HTTP family](elgato-key-light.md) | WiFi (HTTP 9123) | Spec Available | Control Center onboarding (medium) | Elgato / Corsair |
| [Elgato Key Light Air MK.2](elgato-key-light-air-mk2.md) | WiFi (mTLS WSS 9123) + BLE setup | Spec Available (static, untested live) | Control Center or recovered BLE onboarding (medium) | Elgato / Corsair |
| [Netgear Meural Canvas I & II](meural-canvas.md) | WiFi (HTTP 80, unauthenticated) | Spec Available (untested) | SoftAP web page or app QR (low) | Netgear (Meural; line ended 2024) |
| [OSRAM Lightify Gateway](osram-lightify-gateway.md) | WiFi (TCP 4000) | Spec Available | Cloud gone; local only (low) | OSRAM / LEDVANCE |
| [Yeelight Wi-Fi Lights (LAN)](yeelight-wifi.md) | WiFi (TCP 55443) | Spec Available | App + LAN Control toggle (low) | Yeelight (Yeelink) |
| [Gree Air Conditioner (LAN)](gree-ac-lan.md) | WiFi (UDP 7000) | Spec Available | SoftAP + bind (low) | Gree |
| [Midea Air Conditioner (LAN)](midea-ac-lan.md) | WiFi (TCP 6444) | Spec Available | Token from cloud once (low) | Midea |
| [Daikin Wi-Fi Adapters (BRP069/BRP072/BRP084)](daikin-wifi-adapters.md) | WiFi (HTTP 80; HTTPS 443 on BRP072C; UDP 30050 discovery) | Identify-only (untested; key=value reply handler required) | Vendor app onboarding; key + terminal UUID on BRP072C (low) | Daikin (active; no local API on Onecta adapters below fw 2.8.0) |
| [Radio Thermostat CT30/50/80](radiothermostat-ct50.md) | WiFi (HTTP 80) | Spec Available | SoftAP; disable dead cloud (low) | Radio Thermostat (RTCOA) |
| [Smarter iKettle / Coffee](smarter-ikettle.md) | WiFi (port 2081) | Spec Available | SoftAP (low) | Smarter |
| [WeatherFlow Tempest](weatherflow-tempest-udp.md) | WiFi (UDP 50222) | Spec Available | App onboarding (low) | WeatherFlow-Tempest |
| [Fronius Solar Inverter](fronius-solar-api.md) | WiFi (HTTP REST) | Spec Available | Device web UI (low) | Fronius |
| [OpenEVSE Charging Station](openevse.md) | WiFi (HTTP/MQTT) | Spec Available | SoftAP (medium) | OpenEVSE |
| [Xiaomi miIO Protocol](xiaomi-miio.md) | WiFi (UDP 54321) | Spec Available | Mi Home + token (low) | Xiaomi ecosystem |
| [Aqara Hub family (M1S Gen 2 / M2 / P3)](aqara-hub.md) | WiFi (mDNS + UDP 10008 onboarding) | Spec Available | Cloud account binding (hard); steady-state control cloud-relayed | Lumi United (Aqara) |
| [Roborock Robot Vacuum (local)](roborock-local.md) | WiFi (TCP 58867) | Spec Available | Cloud login for local key (low) | Roborock |
| [eufyMake E1 / AnkerMake M5 / M5C](eufymake-e1.md) | WiFi (cloud HTTPS/MQTT + encrypted ThroughTek P2P) | Identify-only (untested) | Account login → fetch/store per-device keys + P2P id; restricted local AP workflow (low) | Anker (eufyMake / AnkerMake) |
| [eufy Robot Lawn Mower E15 / E15 Solo](eufy-mower-e15.md) | WiFi (Tuya 3.5 TCP 6668) | Identify-only (untested) | Vendor onboarding + manual host/device ID/local key (medium) | eufy / Anker Innovations |
| [Valetudo (rooted vacuum)](valetudo.md) | WiFi (HTTP /api/v2) | Spec Available | Requires rooting (low) | Hypfer + community |
| [Parrot Drones (AR.Drone / ARSDK)](parrot-arsdk-drone.md) | WiFi (UDP) | Spec Available | Join drone AP | Parrot |
| [eQ-3 Eqiva Radiator Thermostat](eqiva-eq3-ble-trv.md) | BLE | Spec Available | None (BLE pair on FW 1.20+) | eQ-3 (Eqiva) |
| [Concept2 PM5](concept2-pm5.md) | BLE | Spec Available | None needed | Concept2 |
| [Xiaomi Mi Band / Amazfit](xiaomi-huami-miband.md) | BLE | Spec Available | Auth-key extraction on newer bands (medium) | Xiaomi / Huami (Zepp) |
| [Pebble Smartwatch](pebble-smartwatch.md) | BLE | Spec Available | Bluetooth pairing | Pebble (Rebble / Core revival) |
| [Samsung Galaxy Ring SM-Q509 (bounded second client)](samsung-galaxy-ring.md) | BLE (SAP gestures + standard HR) | Identify-only (untested) | Existing official provisioning and bond (high) | Samsung Electronics |
| [openScale BLE Body Scales](openscale-body-scales.md) | BLE | Spec Available | None needed | Beurer / Medisana / Trisa |
| [iHealth Wireless Scale HS3](ihealth-hs3.md) | Bluetooth Classic SPP | Spec Available (live weight; untested) | Host pairing uncertain (low) | iHealth Labs / Andon Health |
| [Victron Instant Readout (BLE)](victron-instant-readout-ble.md) | BLE (broadcast) | Spec Available | Key from VictronConnect (high) | Victron Energy |
| [JBD / Xiaoxiang Smart BMS](jbd-xiaoxiang-bms-ble.md) | BLE | Spec Available | None needed | Shenzhen Jiabaida (JBD) |
| [Renogy BT-1 / BT-2 Bluetooth Modules](renogy-bt-ble.md) | BLE | Spec Available | None needed | Renogy |
| [Anki Overdrive / Drive Cars](anki-overdrive-ble.md) | BLE | Spec Available | None needed | Anki (defunct) |
| [TTLock / Sciener BLE Locks](ttlock-sciener-ble.md) | BLE | Spec Available | App pairing → per-lock key (medium) | Sciener (many OEM rebrands) |
| [SESAME (CANDY HOUSE) Locks](sesame-candyhouse-ble.md) | BLE | Spec Available | ECDH registration (high) | CANDY HOUSE |
| [Yale Access / August Locks](yale-august-ble.md) | BLE | Spec Available | Offline key from cloud account (medium) | August / Yale (ASSA ABLOY) |
| [Xiaomi M365 E-Scooter](xiaomi-m365-ble.md) | BLE | Spec Available | None needed (unauthenticated) | Xiaomi / Ninebot |
| [Ninebot / Segway E-Scooter](ninebot-segway-ble.md) | BLE | Spec Available | None needed (older FW) | Ninebot-Segway |
| [Electric Unicycles (WheelLog)](euc-wheellog-ble.md) | BLE | Spec Available | None needed | King Song / Gotway / Veteran |
| [Onewheel](onewheel-ble.md) | BLE | Spec Available | Firmware unlock handshake (≥4034) | Future Motion |
| [VESC Motor Controller](vesc-ble-uart.md) | BLE + UART | Spec Available | None needed | VESC project (open) |
| [RuuviTag Sensor](ruuvitag-ble.md) | BLE (broadcast) | Spec Available | None needed | Ruuvi Innovations |
| [b-parasite Soil Sensor](b-parasite-ble.md) | BLE (BTHome v2) | Spec Available | None needed | rbaron (open) |
| [Mopeka Pro Check Tank Sensor](mopeka-pro-check-ble.md) | BLE (broadcast) | Spec Available | Sync-button pairing | Mopeka Products |
| [Reolink IP Camera](reolink-camera.md) | WiFi (RTSP/CGI + Baichuan 9000) | Spec Available | Enable RTSP/ONVIF (low) | Reolink |
| [Amcrest / Dahua IP Camera](amcrest-dahua-camera.md) | WiFi (RTSP + CGI) | Spec Available | Set admin password (low) | Dahua / Amcrest |
| [Hikvision IP Camera (ISAPI)](hikvision-isapi-camera.md) | WiFi (RTSP + ISAPI) | Spec Available | Activate + password (low) | Hangzhou Hikvision |
| [Wyze Cam (docker-wyze-bridge)](wyze-bridge-camera.md) | WiFi (RTSP/HLS via bridge) | Spec Available | Wyze account/API + bridge host (untested) | Wyze Labs |
| [Wyze Bulb Color / Light Strip (encrypted LAN)](wyze-mesh-light-lan.md) | WiFi (encrypted HTTP 88) | Spec Available | Vendor BLE/cloud setup + enr (untested) | Wyze Labs |
| [Wyze Cam (legacy official RTSP)](wyze-legacy-rtsp.md) | WiFi (RTSP, exact legacy firmware) | Spec Available | App enable; optional advanced microSD flash (untested) | Wyze Labs |
| [Bambu Lab 3D Printer (LAN)](bambu-lab-lan.md) | WiFi (MQTT 8883 + FTPS + RTSPS) | Spec Available | Enable LAN mode + access code (low) | Bambu Lab |
| [PrusaLink (MK4 / XL / Mini)](prusalink-local-api.md) | WiFi (HTTP /api/v1) | Spec Available | Enable PrusaLink; API key (low) | Prusa Research |
| [AM43 / A-OK Blind Motor](am43-blind-motor.md) | BLE | Spec Available | None needed (limits set at the motor) | A-OK / Zemismart |
| [Instant Pot Smart Bluetooth](instant-pot-smart-bluetooth.md) | BLE | Spec Available | BLE bond via Adjust button (medium) | Instant Brands (app withdrawn) |
| [TiVo Network Remote](tivo-network-remote.md) | LAN (TCP 31339) | Spec Available | Enable Network Remote Control (medium) | TiVo / Xperi |
| [Drobo NAS Status Daemon](drobo-nasd-status.md) | LAN (TCP 5000) | Spec Available | None needed | Drobo (liquidated) |
| [Hot Wheels id Race Portal](hot-wheels-id-race-portal.md) | BLE | Spec Available | None needed (connect and subscribe) | Mattel (id system discontinued 2023) |
| [Hasbro Furby Connect](hasbro-furby-connect.md) | BLE | Spec Available | None needed (connect, keep-quiet writes) | Hasbro (app deprecated; unsupported) |
| [Kano Coding Wand](kano-coding-wand.md) | BLE | Spec Available | None needed (connect and subscribe) | Kano Computing (in administration 2023) |
| [Artiphon Orba 2](artiphon-orba-2.md) | BLE-MIDI + SysEx | Spec Available | None needed (one central) | Artiphon (liquidated 2025) |
| [Petronics Mousr](petronics-mousr.md) | BLE (Nordic UART) | Spec Available | None found (untested) | Petronics (consumer product abandoned) |
| [Enel X Way JuiceBox](enel-x-juicebox.md) | WiFi (UDP, charger-initiated; telnet 2000) | Spec Available | Setup AP + DNS/NAT/telnet re-point (medium) | Enel X Way (shutdown 2024-10-11) |
| [Bose Sleepbuds II](bose-sleepbuds-ii.md) | BLE | Spec Available | None needed (connect per bud) | Bose (Sleep app withdrawn 2025-07-21) |
| [QardioArm (A100/A101) Blood Pressure Monitor](qardio-arm.md) | BLE (standard BP service + vendor command) | Spec Available | BLE bonding; pinhole clears bond (medium) | Qardio (bankrupt; cloud down 2025-04-29) |
| [QardioArm 2 (A200) Blood Pressure Monitor](qardio-arm-2.md) | BLE (standard BP service + vendor control/status) | Spec Available (identify-only) | Legacy bonding plus conditional provisioned login; bespoke handler required | Qardio (shut down; cloud offline) |
| [Yummly Smart Thermometer](yummly-smart-thermometer.md) | BLE | Spec Available | None needed (answer a one-byte challenge) | Yummly / Whirlpool (shutdown 2024-12) |
| [Sengled Wi-Fi Smart Bulbs](sengled-wifi-bulb.md) | WiFi (UDP 9080 JSON / MQTT) | Spec Available | SoftAP UDP re-provisioning to own broker (medium) | Sengled (cloud failing since 2025-06) |
| [IKEA TRÅDFRI Gateway (E1526)](ikea-tradfri-gateway.md) | LAN (CoAP over DTLS, UDP 5684) | Spec Available | PSK enrolment with the label security code (medium) | IKEA (no new features since 2024-04) |
| [Hörmann BiSecur Gateway](hormann-bisecur-gateway.md) | LAN (UDP 4001 discovery, TCP 4000) | Spec Available | Log in as a gateway user (medium) | Hörmann (replaced by homee) |
| [Insteon Hub (2245-222 / 2242-222)](insteon-hub.md) | LAN (HTTP 25105 / TCP 9761) | Spec Available | Label credentials, Basic auth (medium) | Insteon (cloud outage 2022; revived) |
| [Keto-Mojo GK+ Glucose & Ketone Meter](keto-mojo-gk-plus.md) | BLE | Spec Available | None needed (connect and request records) | Keto-Mojo (active) |
| [Yogasleep Dohm Connect](yogasleep-dohm-connect.md) | BLE | Spec Available | Bond after a top-button hold, read the device ID (medium) | Yogasleep / Marpac (active; app neglected) |
| [Orbit B-hyve Bluetooth Hose Timers](orbit-bhyve-ble.md) | BLE (encrypted) | Spec Available | Export the network key once from the Orbit account (medium) | Orbit (active) |
| [LIVISI SmartHome (SHC 1 / SHC 2)](livisi-smarthome.md) | LAN (HTTP 8080, WebSocket events) | Spec Available | Local SmartHome on; local password, token login (medium) | LIVISI (servers off 2024-03-01) |
| [Qingping / ClearGrass Sensors (stock BLE)](qingping-stock-ble.md) | BLE (passive 0xFDCD service data) | Spec Available | None needed (no connection) | Qingping / ClearGrass |
| [Ecosense / FTLab RadonEye RD200](ecosense-radoneye-rd200.md) | BLE (two generations) | Spec Available | None needed (one central) | FTLab / Ecosense |
| [SolarEdge Inverters (Modbus TCP / SunSpec)](solaredge-modbus-tcp.md) | WiFi/LAN (Modbus TCP 1502 / 502) | Spec Available | Turn Modbus TCP on in SetApp or the inverter menu (medium) | SolarEdge (active; cloud API V1 retired Nov 2026) |
| [Apple AirPort Extreme / Time Capsule / Express (ACP)](apple-airport-acp.md) | LAN (ACP on TCP 5009, Bonjour) | Spec Available | Base-station admin password; SRP login (medium) | Apple (discontinued 2018) |
| [Philips Wi-Fi Air Purifiers and Humidifiers (encrypted CoAP)](philips-air-coap.md) | WiFi (CoAP UDP 5683, encrypted) | Spec Available | Philips app joins it to Wi-Fi once; then no account (medium) | Philips / Versuni (active) |
| [Quicklynks BM2 Battery Monitor](quicklynks-bm2.md) | BLE GATT + passive advertisements | Spec Available | None needed (read-only) | Quicklynks |
| [WaterRower ComModule / SmartRow](waterrower-smartrow.md) | BLE FTMS + SmartRow ASCII | Spec Available | None needed (local telemetry) | WaterRower |
| [WaterRower S4 / S5 Monitor (USB)](waterrower-s4-s5.md) | USB serial (19200, ASCII) | Identify-only (untested) | Cable only (high) | WaterRower (active) |
| [Keiser M Series (M3i, M3iX, M5i)](keiser-m-series.md) | BLE (broadcast only) | Spec Available (untested) | None needed (medium) | Keiser (active) |
| [Huepar S60-BT Laser Distance Meters](huepar-s60-bt.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Huepar |
| [UNI-T Bluetooth Environmental Meters](uni-t-environmental-meters.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | UNI-T |
| [Tramex Data Loggers and Moisture Meters](tramex-moisture-meters.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Tramex |
| [Hioki Instruments with the Z3210 Adapter](hioki-z3210-instruments.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Hioki |
| [OWON Bluetooth Multimeters](owon-bluetooth-multimeter.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | OWON |
| [Skywatch BL Pocket Weather Stations](skywatch-bl.md) | BLE | Spec Available (untested) | Pair on first use; `ble_direct` (medium) | JDC Electronic SA |
| [Teltonika EYE Sensor (BTSMP1)](teltonika-eye-sensor.md) | BLE (passive) | Spec Available (untested) | None required; `ble_direct` (medium) | Teltonika |
| [RainPoint HCS048B Water Flow Meter](rainpoint-hcs048b.md) | BLE (passive) | Spec Available (untested) | None required; `ble_direct` (medium) | RainPoint |
| [Powerpal Energy Monitor](powerpal.md) | BLE | Spec Available (untested) | Once in the vendor's app, then read it with its six-digit code (medium) | Powerpal |
| [Anova Precision Oven](anova-precision-oven.md) | Wi-Fi (cloud) | Spec Available (untested) | Access token from the app; `cloud_account` (medium) | Anova Culinary |
| [NETGEAR Nighthawk and Orbi Routers](netgear-soap-routers.md) | Wi-Fi / LAN | Identify-only (untested) | None required; `none` (medium) | NETGEAR |
| [Meshtastic Radios](meshtastic-radio.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Various (Meshtastic firmware) |
| [Arlo Cameras With Your Own Base Station](arlo-pro-base-station-cameras.md) | Wi-Fi | Spec Available (untested) | Join your own access point; `wps` (low) | Arlo |
| [Honeywell HPA250B Air Purifier](honeywell-hpa250b.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Kaz (Honeywell brand) |
| [NutriBullet Balance](nutribullet-balance.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | NutriBullet |
| [Air Mentor Pro](air-mentor-pro.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | CoAsia |
| [Oregon Scientific Weather@Home](oregon-weather-at-home.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Oregon Scientific |
| [Grundfos ALPHA3](grundfos-alpha3.md) | BLE | Spec Available (untested) | Pair at the pump; `ble_direct` (medium) | Grundfos |
| [Logitech POP Home Switch](logitech-pop-switch.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Logitech |
| [Duravit SensoWash Starck f](duravit-sensowash-starck-f.md) | BLE | Spec Available (untested) | Button press for a key; `ble_direct` (medium) | Duravit |
| [Geberit AquaClean](geberit-aquaclean.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Geberit |
| [OOLER Sleep System](ooler-sleep-system.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Kryo (ChiliSleep, now Sleepme) |
| [Eaton HALO Home](eaton-halo-home.md) | BLE | Spec Available (untested) | Mesh passphrase from the cloud; `ble_direct` (medium) | Cooper Lighting Solutions (formerly Eaton) |
| [Flexwarm / 8K Heated Coat](flexwarm-8k-heated-coat.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Flexwarm (8K) |
| [Härkila HEAT Control Clothing](harkila-heat-control.md) | BLE | Spec Available (untested) | None required; hold the control button once to pair; `ble_direct` (medium) | Härkila |
| [Keis iControl Heat Controller](keis-icontrol.md) | BLE | Spec Available (untested) | None required; confirm once with the controller's button; `ble_direct` (medium) | Keis Apparel |
| [Hotronic XLP BT Battery Packs](hotronic-xlp-bt.md) | BLE | Spec Available (untested) | None required; pair each pack once from its pairing mode; `ble_direct` (medium) | Hotronic (Wintersteiger) |
| [Digitsole Warm Series Insoles](digitsole-warm-series.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Digitsole (Zhortech) |
| [clim8 Clim8 and Glove8 Heated Clothing](clim8-core8-glove8.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | clim8 |
| [clim8 Power8 Heated Clothing](clim8-power8.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | clim8 |
| [ThermaCELL ProFLEX Heated Insoles and Heat Pack](thermacell-heated-insoles.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Schawbel Technologies (ThermaCELL) |
| [Quanta Vici Smart Heated Gloves](quanta-vici-heated-gear.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Quanta Vici |
| [Heatlover Heated Clothing](heatlover-heated-gear.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Heatlover (9286-7373 Quebec Inc.) |
| [WARMFT Heated Gear](warmft-heated-gear.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Shenzhen Luona Technology |
| [Savior Heat and Snow Deer Heated Gear](savior-heat.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Shenzhen Eigday Heating (Savior Heat, Snow Deer) |
| [Macna Heated Motorcycle Gear](macna-heated-gear.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Macna |
| [Furygan Fury Heat System Gloves](furygan-heat-system.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Furygan (electronics by Lucie Labs) |
| [Dr.warm Heated Gear](dr-warm-heated-gear.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Dongguan S-King (Dr.warm) |
| [Thermrup Smart Heat Duo Insoles](thermrup-smart-heat.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Zewox (Thermrup) |
| [A&D UA-651BLE Blood Pressure Monitor](and-ua-651ble.md) | BLE | Spec Available (untested) | None required, but bond first (hold START until Pr); `ble_direct` (medium) | A&D Medical |
| [greenTEG CORE Body Temperature Sensor](greenteg-core.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | greenTEG AG |
| [Favero Assioma Power Meter Pedals](favero-assioma.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Favero Electronics |
| [OpenBCI Ganglion](openbci-ganglion.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | OpenBCI |
| [Rapsodo MLM2PRO](rapsodo-mlm2pro.md) | BLE | Spec Available (untested) | None required for status; pair in the OS; `ble_direct` (medium) | Rapsodo |
| [Shearwater Dive Computers](shearwater-dive-computers.md) | BLE | Spec Available (untested) | None required; start Bluetooth from the menu; `ble_direct` (medium) | Shearwater Research |
| [SOOIL Dana Insulin Pumps](sooil-dana-insulin-pumps.md) | BLE | Identify-only (untested) | Pair in the maker's app or AndroidAPS; `device_ui` (low) | SOOIL Development |
| [BACtrack Bluetooth Breathalyzers](bactrack-breathalyzers.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | BACtrack |
| [Zephyr BioHarness 3 and HxM BT](zephyr-bioharness.md) | Bluetooth Classic | Spec Available (untested) | Pair once (HxM PIN 1234); `bt_classic_pairing` (medium) | Zephyr Technology (Medtronic) |
| [GME XRS Connect UHF CB Radios](gme-xrs-connect.md) | Bluetooth Classic | Spec Available (untested) | Required; `bt_classic_pairing` (medium) | GME |
| [CTEK CS ONE Battery Charger (Gen 2)](ctek-cs-one-gen2.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | CTEK |
| [Tohnichi CEM3-G-BT Torque Wrench](tohnichi-cem3-g-bt.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Tohnichi |
| [RADEX RD1212-BT Geiger Counter](radex-rd1212-bt.md) | BLE | Spec Available (untested) | None required; `ble_direct` (low) | Quarta-Rad |
| [Casella dBadge2 Noise Dosimeter](casella-dbadge2.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Casella |
| [Tanita Body Composition Monitors (My TANITA)](tanita-mytanita-body-composition.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Tanita |
| [SKF QuickCollect Vibration Sensor](skf-quickcollect-cmdt-391.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | SKF |
| [SOLA GO! smart Digital Level](sola-go-smart.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | SOLA |
| [Hanna HALO2 pH Tester](hanna-halo2.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Hanna Instruments |
| [Honeywell BW Solo Gas Detector](honeywell-bw-solo.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Honeywell |
| [Nix Mini 2 and Pro 2 Color Sensors](nix-mini-2-pro-2.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Nix Sensor |
| [Testo Smart Probes (405i, 549i)](testo-smart-probes.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Testo |
| [Cassia Bluetooth Gateways](cassia-bluetooth-gateways.md) | Wi-Fi/LAN (HTTP) | Identify-only (untested) | Required; `softap_http` (high) | Cassia Networks |
| [Shokz OpenRun Pro 2 and OpenSwim Pro](shokz-headphones.md) | Bluetooth Classic (RFCOMM) | Spec Available (untested) | Ordinary pairing; `bt_classic_pairing` (medium) | Shokz |
| [Godox UL60Bi Lite](godox-ul60bi-lite.md) | BLE (Bluetooth Mesh) | Identify-only (untested) | Add to a mesh; `ble_provisioning` (medium) | Godox |
| [SpeedyBee Flight Controllers (Bluetooth)](speedybee-flight-controllers.md) | BLE | Identify-only (untested) | None required; `ble_direct` (medium) | SpeedyBee |
| [BBC micro:bit](bbc-microbit.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Micro:bit Educational Foundation |
| [Nordic Thingy:52](nordic-thingy52.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Nordic Semiconductor |
| [Adafruit Bluefruit LE](adafruit-bluefruit-le.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Adafruit |
| [Arduino Nano 33 BLE Sense (Science Journal)](arduino-nano-ble-sense.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Arduino |
| [Epson LabelWorks LW-600P](epson-labelworks-lw600p.md) | Bluetooth Classic (RFCOMM, SPP) | Spec Available (untested) | Ordinary pairing; `bt_classic_pairing` (medium) | Epson |
| [Zebra ZQ500 Series Mobile Printers](zebra-zq5-mobile-printers.md) | BLE | Identify-only (untested) | None required; `ble_direct` (medium) | Zebra Technologies |
| [OM SYSTEM and Olympus Cameras (OM Image Share)](om-system-cameras.md) | BLE + Wi-Fi (HTTP) | Identify-only (untested) | Scan the camera's QR code; `ble_direct` (medium) | OM Digital Solutions |
| [Dual XGPS150A and XGPS160 GPS Receivers](dual-xgps-receivers.md) | Bluetooth Classic (RFCOMM, SPP) | Spec Available (untested) | Ordinary pairing, code 0000 or 1234; `bt_classic_pairing` (medium) | Dual Electronics |
| [BLE-MIDI (reference)](ble-midi.md) | BLE | Spec Available (untested) | Reference, no setup | MIDI Association (open standard) |
| [Atlas Wearables Wristband](atlas-wristband.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Atlas Wearables (Shut down) |
| [Pantelligent Smart Frying Pan](pantelligent.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Pantelligent (Shut down) |
| [Revogi Delite Bluetooth Lights](revogi-delite.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Revogi (Unsupported) |
| [Senic Nuimo Controller](senic-nuimo.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Senic (Unsupported) |
| [Nautilus and Schwinn Bluetooth Consoles](nautilus-schwinn-consoles.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Nautilus / Schwinn (Unsupported) |
| [Pacif-i Smart Pacifier](pacifi-smart-pacifier.md) | BLE (broadcast only) | Spec Available (untested) | None required; `ble_direct` (medium) | Blue Maestro (Unsupported) |
| [PetSafe SMART DOG Trainer](petsafe-smart-dog-trainer.md) | BLE | Spec Available (untested) | ble_direct + owner PIN (medium) | PetSafe (active) |
| [Peloton Bike (PL-01) sensor cable](peloton-bike-pl01.md) | Wired serial (19200, RS-232 levels) | Identify-only (untested; level converter required) | Cable tap (medium) | Peloton (active) |
| [Radtel RT-950 Pro](radtel-rt-950-pro.md) | Serial (programming cable) | Identify-only (untested, read-only) | Cable only (medium) | Radtel |
| [DENALI CANsmart / HEX ezCAN](denali-cansmart.md) | USB HID | Identify-only (untested) | Cable only (medium) | HEX Innovate / DENALI |
| [Sensel Morph (USB)](sensel-morph.md) | USB serial (binary registers) | Identify-only (untested) | Cable only (high) | Sensel (product discontinued) |
| [Oral-B iO Smart Brush and iO Sense Charger](oral-b-io-smartbrush.md) | BLE GATT + manufacturer advertisements | Spec Available | None needed for brush reads; charger provisioning unresolved | Procter & Gamble |
| [Eye-Fi X2 / Mobi / Mobi Pro Wi-Fi SD Cards](eye-fi-cards.md) | WiFi (card-initiated HTTP/SOAP 59278) | Spec Available (untested) | Existing card configuration required; reset-card activation unsolved | Eye-Fi (services discontinued) |
| [Pentair ScreenLogic / ScreenLogic2 Protocol Adapter](pentair-screenlogic.md) | LAN (UDP 1444 discovery; binary TCP, port 80) | Spec Available (untested; read-only entities) | Wired, no credential on the LAN (medium) | Pentair (active; cloud only for remote access) |
| [Truma iNet X / iNet X Pro](truma-inet-x.md) | BLE (CBOR; strict read-only) | Spec Available (untested) | Add-device Just Works bond (medium) | Truma |
| [Truma iNet Box (legacy)](truma-inet-box.md) | BLE Nordic UART (ASCII TRBT) | Spec Available (untested) | Pairing unknown; read-only confirmation (low) | Truma |
| [94Fifty Smart Sensor Basketball](94fifty-basketball.md) | Bluetooth Classic | Spec Available (untested) | none (medium) | InfoMotion Sports Technologies Inc. |
| [Sony Smart Tennis Sensor SSE-TN1W](sony-smart-tennis-sensor.md) | Bluetooth Classic (vendor RFCOMM/ATCAP) | Identify-only (untested; read-only queries/raw samples/stop) | Host Bluetooth pairing + SSE-TN1/custom-SDP verification (medium) | Sony |
| [AB Shutter 3 and generic Bluetooth HID shutter remotes](ab-shutter-3.md) | Bluetooth Classic | Spec Available (untested) | bt_classic_pairing (medium) | Various OEMs |
| [Acaia Coffee Scales (Pearl / Lunar / Pyxis)](acaia-coffee-scale.md) | BLE | Spec Available (untested) | ble_direct (medium) | Acaia |
| [AC Infinity UIS Controller (BLE)](acinfinity-uis-controller.md) | BLE | Spec Available (untested) | ble_direct (medium) | AC Infinity Inc. |
| [QuietCool Smart Attic Fan Controller (V1/V2 BLE)](quietcool-smart-attic-fan.md) | BLE (JSON, V1/V2) | Identify-only (untested; fragmented-JSON/login handler required) | Existing PhoneID or application Pair mode (medium) | QuietCool (active) |
| [Anker soundcore Earbuds, Headphones and Speakers](anker-soundcore.md) | Bluetooth Classic | Spec Available (untested) | bt_classic_pairing (medium) | Anker Innovations Limited |
| [Apple AirPods Pro 3 (Classic AAP)](apple-airpods-pro-3-aap.md) | Bluetooth Classic L2CAP | Spec Available (untested; identify-only) | Existing Android bond; front-case double-tap (medium) | Apple |
| [Anova Precision Cooker (original)](anova-precision-cooker.md) | BLE | Spec Available (untested) | ble_direct (medium) | Anova Applied Electronics |
| [Anova Precision Cooker Mini](anova-precision-cooker-mini.md) | BLE | Spec Available (untested) | ble_direct (medium) | Anova Applied Electronics |
| [Anova Precision Cooker Nano](anova-precision-cooker-nano.md) | BLE | Spec Available (untested) | ble_direct (medium) | Anova Applied Electronics |
| [Beddit Sleep Tracker (Bluetooth Classic generation)](beddit-2-sleep-tracker.md) | Bluetooth Classic | Spec Available (untested) | none (low) | Beddit (Apple) |
| [Beddit Sleep Monitor 3 / 3.5](beddit-sleep-monitor.md) | BLE | Spec Available (untested) | ble_direct (low) | Beddit (Apple) |
| [Big Ass Fans i6 / es6 / Haiku (firmware 3.x)](big-ass-fans-i6.md) | WiFi | Spec Available (untested) | ble_provisioning (low) | Big Ass Fans (Delta T LLC) |
| [Big Ass Fans Haiku with SenseME (legacy firmware)](big-ass-fans-senseme.md) | WiFi | Spec Available (untested) | softap_udp (low) | Big Ass Fans (Delta T LLC) |
| [Blueair Cabin P2i Car Air Purifier](blueair-cabin-p2i.md) | BLE | Spec Available (untested) | ble_direct (medium) | Blueair AB |
| [BlueDriver Bluetooth Pro OBD-II Scan Tool](bluedriver-obd2.md) | BLE | Spec Available (untested) | ble_direct (medium) | Lemur Vehicle Monitors |
| [Blueriiot Blue Connect (Go / Plus) pool analyser](blueriiot-blue-connect.md) | BLE | Spec Available (untested) | ble_direct (medium) | Blueriiot / Fluidra |
| [Boosted boards and Boosted Rev](boosted-boards.md) | BLE | Spec Available (untested) | ble_direct (medium) | Boosted Inc. |
| [Piaggio gitamini / gita pro](piaggio-gita-mini.md) | BLE | Spec Available (untested) | QR registration + ECDH/session (medium) | Piaggio Fast Forward |
| [Brother P-touch Cube label printers](brother-ptouch-cube.md) | Bluetooth Classic | Spec Available (untested) | bt_classic_pairing (medium) | Brother Industries, Ltd. |
| [Eurotronic Comet Blue Radiator Thermostat](eurotronic-comet-blue.md) | BLE | Spec Available (untested) | ble_direct (high) | Eurotronic Technology GmbH |
| [Even Realities G1 Smart Glasses](even-g1-glasses.md) | BLE | Spec Available (untested) | ble_direct (medium) | Even Realities |
| [Exway electric skateboards](exway-eskate.md) | BLE | Spec Available (untested) | ble_direct (low) | Exway |
| [Fisher-Price Lumalou Better Bedtime Routine System](fisher-price-lumalou.md) | BLE | Spec Available (untested) | ble_direct (medium) | Fisher-Price (Mattel) |
| [Furbo Dog Camera](furbo-dog-camera.md) | WiFi / TUTK P2P + BLE setup | Spec Available (untested) | ble_provisioning (low) | Tomofun Co., Ltd. |
| [Gocycle G4 / G4i / G4i+](gocycle-ebike.md) | BLE | Spec Available (untested) | ble_direct (low) | Karbon Kinetics Ltd |
| [Hestan Cue Smart Cooking System](hestan-cue.md) | BLE | Spec Available (untested) | ble_direct (low) | Hestan Smart Cooking |
| [HT36 Smartwatch](ht36-smartwatch.md) | BLE | Spec Available (untested) | ble_direct (medium) | Unbranded (YC nadal SDK platform) |
| [HumsiENK Smart BMS](humsienk-bms.md) | BLE | Spec Available (untested) | ble_direct (high) | HumsiENK |
| [InMotion Electric Unicycles](inmotion-euc.md) | BLE | Spec Available (untested) | ble_direct (medium) | INMOTION Technologies |
| [Insta360 360° and action cameras](insta360-camera.md) | BLE + WiFi TCP | Spec Available (untested) | ble_direct (low) | Insta360 (Arashi Vision Inc.) |
| [iopool EcO / EcO Salt pool water monitor](iopool-eco.md) | BLE | Spec Available (untested) | ble_direct (medium) | iopool SA |
| [ChefSteps Joule Sous Vide](joule-sous-vide.md) | BLE | Spec Available (untested) | ble_provisioning (medium) | Breville (formerly ChefSteps) |
| [Kinsa Smart Thermometers](kinsa-thermometer.md) | BLE | Spec Available (untested) | ble_direct (medium) | Kinsa Inc. |
| [LEGO Smart Play Smart Brick](lego-smart-play.md) | BLE | Spec Available (untested) | ble_direct (medium) | LEGO |
| [Lippert OneControl BLE Gateway](lippert-onecontrol-ble.md) | BLE | Spec Available (untested) | button_pairing (medium) | Lippert Components (LCI) |
| [Marshall Bluetooth Headphones, Earbuds and Speakers](marshall-bluetooth.md) | BLE | Spec Available (untested) | ble_direct (medium) | Zound Industries (Marshall) |
| [Meizu MYVU / Star Air AR Glasses](meizu-myvu-glasses.md) | BLE + Bluetooth Classic relay | Spec Available (untested) | ble_direct (medium) | Meizu |
| [Pix Backpack / Pix Mini](pix-backpack.md) | BLE | Spec Available (untested) | ble_direct (medium) | Pix Inc. |
| [Weber iGrill Bluetooth Thermometers](weber-igrill.md) | BLE | Spec Available (untested) | ble_direct (medium) | Weber-Stephen Products (formerly iDevices) |
| [LOY / LOYPRO Helmet LED Displays](loypro-led-display.md) | BLE | Minimally verified (information query) | Read-only confirmation (high) | LOY / YSKJ OEM family |
| [Canon Ivy 2 / Zoemini 2 / iNSPiC PV-223](canon-ivy-zoemini.md) | Bluetooth Classic (RFCOMM/SPP) | Spec Available (untested) | bt_classic_pairing (medium) | Canon |
| [KING JIM TEPRA Lite LR30](king-jim-tepra-lite.md) | BLE | Spec Available (untested) | ble_direct (medium) | KING JIM |
| [Root Coding Robot (RT0 / RT1)](sam-root-robot.md) | BLE | Spec Available (untested) | ble_direct (medium) | Root Robotics / SAM Labs |
| [Brother Skitch PP1](brother-skitch-pp1.md) | BLE | Spec Available (untested; information/status) | Pairing unknown (low) | Brother |
| [Genki Wave](genki-wave.md) | BLE + BLE-MIDI | Spec Available (untested) | Manual selection (low) | Genki |
| [Sphero Specdrums](sphero-specdrums.md) | BLE-MIDI + R2 GATT | Spec Available (bounded; untested) | Owner selection; pairing unknown (low) | Sphero (product discontinued) |
| [Teenage Engineering OP-Z](teenage-engineering-op-z.md) | BLE-MIDI + USB | Spec Available (untested) | Manual BLE-MIDI selection (low) | teenage engineering |
| [Sensirion BLE Gadgets](sensirion-ble-gadgets.md) | BLE (passive + GATT logger) | Spec Available (untested) | Model-specific (low) | Sensirion |
| [Sensirion SHT31 Smart Humigadget](sensirion-sht31-smart-gadget.md) | BLE | Spec Available (untested) | ble_direct (medium) | Sensirion |
| [Spotify Car Thing with Bridgething](spotify-car-thing-bridgething.md) | Bluetooth Classic RFCOMM + iAP2/WebSocket | Identify-only (untested) | Custom firmware + Bluetooth pairing (medium) | Spotify / Bridgething |
| [Nabaztag/tag with ServerlessNabaztag](nabaztag-tag-serverless.md) | WiFi HTTP | Spec Available (untested) | Custom firmware + head-button SoftAP (medium) | Violet / Mindscape / ServerlessNabaztag |
| [PicoBrew PicoStill](picobrew-picostill.md) | WiFi HTTP (read-only) | Identify-only (untested) | Setup through the still's own access point, or already networked | PicoBrew |
| [Blackmagic Cinema Cameras with Bluetooth](blackmagic-cinema-cameras.md) | BLE GATT | Spec Available (untested) | Six-digit camera-screen bonding (medium) | Blackmagic Design |
| [Combustion Predictive Thermometer](combustion-predictive-thermometer.md) | BLE (passive + GATT) | Spec Available (untested) | None needed (medium) | Combustion Inc. |
| [Hunter NODE-BT](hunter-node-bt.md) | BLE GATT | Spec Available (untested; upstream two-station core) | Owner-PIN application login (high) | Hunter Industries |
| [Easee Charge Max](easee-charge-max.md) | BLE (ATT bond + EC-JPAKE/AES-GCM) | Spec Available (untested) | OS bond + label PIN/serial; active BLE proxy (high) | Easee AS |
| [ANT Smart BMS](ant-smart-bms.md) | BLE GATT (two generations) | Spec Available (untested) | None on open units; optional app secret (high) | Shenzhen ANT (Zhuofeng) |
| [Pine64 PineTime with InfiniTime 1.16.0](pinetime-infinitime.md) | BLE (bidirectional CTS/ANS) | Spec Available (untested) | None needed; exact firmware check (medium) | Pine Store Limited |
| [NeuroSky MindWave Mobile (original)](neurosky-mindwave.md) | Bluetooth Classic RFCOMM/SPP | Spec Available (untested) | bt_classic_pairing (medium) | NeuroSky, Inc. |
| [Parrot Zik / Zik 2.0 / Zik 3](parrot-zik.md) | Bluetooth Classic RFCOMM (vendor service) | Spec Available (untested) | bt_classic_pairing (medium) | Parrot SA |
| [MyKronoz ZeTime](mykronoz-zetime.md) | BLE | Identify-only (untested) | Dedicated session handler required | MyKronoz |
| [Espruino Bangle.js 1 and 2](banglejs-watches.md) | BLE Nordic UART | Identify-only (untested) | Manual selection + read-only ver gate, then dedicated multi-write handler | Espruino / Pur3 Ltd |
| [YUNMAI Mini / SE / X / Mini 2S](yunmai-scales.md) | BLE GATT or passive broadcast | Spec Available (untested; sanitized capture) | Configuration commands; dedicated measurement handler | YUNMAI |
| [ALLPOWERS R600 (hardware 0.3, read-only)](allpowers-r600.md) | BLE | Identify-only (untested) | Dedicated handler required; current-session revision check | ALLPOWERS |
| [DJI Power 2000 / 1000 V2 / 1000 Mini and original 1000 boundary](dji-power-ble.md) | BLE (authenticated DUML) | Identify-only (untested) | Existing owner binding + exported pair_key + dedicated authenticated/keyed handler; writes advanced and attended | DJI |
| [RENPHO R-Q002 N exercise bike](renpho-r-q002-n.md) | BLE FTMS + Cycling Power / conditional CSC | Identify-only (untested; public capture) | Dedicated FTMS/CSC handler required | RENPHO / Joicom |
| [Remootio 2 / 3 (WebSocket API v3)](remootio-garage-door.md) | WiFi WebSocket 8080 + BLE setup | Identify-only (untested) | Dedicated encrypted-session handler + owner API keys required | Remootio / Assemblabs |
| [Ozobot Evo (native RPC)](ozobot-evo.md) | BLE | Identify-only (untested) | Manual Evo verification + post-connect gate + dedicated native-RPC handler required | Ozobot / Ozo Edu |
| [LOOI Robot L-01](looi-robot-l01.md) | BLE | Identify-only (untested) | Manual model/GATT confirmation; attended motion and dedicated sequence/OTA handlers required | TangibleFuture |
| [Felicita Arc](felicita-arc.md) | BLE | Identify-only (untested) | Dedicated Arc handler and first-frame validation required | Felicita Coffee |
| [ThermoWorks BlueDOT](thermoworks-bluedot.md) | BLE | Identify-only (untested) | Dedicated BlueDOT handler and status-gated readings required | ThermoWorks |
| [Sportstech F15 / F31](sportstech-f15-f31.md) | BLE | Identify-only (untested; public capture) | Dedicated frame handler required | Sportstech |
| [Brother My Stitch Monitor embroidery machines](brother-embroidery-lan.md) | WiFi (SNMPv1 + HTTPS) | Spec Available (untested; read-only monitoring) | On-device Wi-Fi + user-approved TLS pin (medium) | Brother |
| [Cricut legacy USB cutters](cricut-legacy-usb.md) | USB serial (query-only) | Spec Available (untested) | Manual model/port selection (medium) | Cricut / Provo Craft |
| [Oclean BLE Smart Toothbrushes](oclean-toothbrushes.md) | BLE | Identify-only (untested) | Dedicated DIS-first model-routed handler required | Oclean |
| [Lenz Heated Wear Battery Packs](lenz-heat-battery.md) | BLE GATT (ASCII records) | Spec Available (untested) | None needed; 10 s button hold for pairing mode (medium) | Lenz Products |
| [Gerbing / Gyde Thermogauge](gerbing-thermogauge.md) | BLE | Spec Available (minimally verified) | None needed | Gerbing / Gyde (line discontinued) |
| [HOTWIRED / ADDHEAT / Venture Heat Heated Gear](hotwired-heated-gear.md) | BLE | Spec Available (untested) | None needed | MEC Addheat / Comoto / Venture Heat |
| [Laifen Wave and Wave Pro](laifen-wave.md) | BLE GATT (version-scoped AA and 0x5A) | Identify-only (untested) | Exact-dialect, length/XOR-validating handler required; pairing unknown | Laifen |
| [BlueMaestro Tempo Disc Environmental Sensors](bluemaestro-tempo-disc.md) | BLE (passive) | Identify-only (untested) | Dedicated measurement handler required | Blue Maestro |
| [HYDRAO Smart Shower Head (First, Aloe)](hydrao-smart-shower.md) | BLE GATT (water-powered; connect while running) | Spec Available (untested) | None needed; run water to wake (medium) | Smart & Blue (HYDRAO) |
| [SensorBlue ThermoBeacon Hygrometers](sensorblue-thermobeacon.md) | BLE (passive) | Identify-only (untested) | Manual compound verification + dedicated measurement handler | SensorBlue / SEVEN-LIKE |
| [SOMA Smart Shades 2 / Tilt 2 / Smart Shades 3](soma-smart-shades.md) | BLE | Identify-only (untested) | Dedicated V2 generation + byte-1 Tilt-bit selection handler required | Wazombi Labs |
| [Flic 2 and Flic Duo](flic-2-duo.md) | BLE | Identify-only (untested) | Dedicated signed-session/reliable-event handler required | Shortcut Labs |
| [VanMoof S3 / X3 (legacy 6acc55)](vanmoof-s3-x3.md) | BLE (encrypted GATT) | Identify-only (untested) | Existing owner key + dedicated encrypted/attended-control handler | VanMoof |
| [Specialized Turbo TCX2 (owner-export session)](specialized-turbo-tcx2.md) | BLE (CRC + AES-128-CTR) | Identify-only (untested) | Existing wrapped/raw owner key + dedicated encrypted-session handler; initial cloud key retrieval | Specialized |
| [Withings Body Smart WBS13 / Body Comp WBS12](withings-body-smart-comp-ble.md) | BLE (WPP) | Identify-only (untested) | Existing kl + six-digit bond + dedicated WPP handler | Withings |
| [Withings Body / Nokia Body WBS06](withings-body-wbs06-classic.md) | Bluetooth Classic (incoming RFCOMM) | Identify-only (untested) | Existing kl + Just Works bond + local BlueZ listener | Withings |
| [Jawbone Jambox / Big Jambox / Mini Jambox](jawbone-jambox.md) | Bluetooth Classic (SPP control + A2DP/HFP); USB firmware | Identify-only (untested) | bt_classic_pairing (low); control channel documented, never replayed on hardware | Jawbone (AliphCom) |
| [LeakSmart Zigbee Water Valve](leaksmart-valve-zigbee.md) | Zigbee HA 1.2 | Spec Available (untested) | Replacement coordinator + five-press join (medium) | Waxman Consumer Products Group |
| [Wyze Lock Bolt v1 (WLCKB1)](wyze-lock-bolt.md) | BLE (encrypted L1/L2) | Identify-only (untested) | Manual v1 selection + exported credentials + dedicated legacy handler | Wyze Labs |
| [Danalock V3 (DMI BLE)](danalock-v3-ble.md) | BLE (DMI/RPD/TLS/AFI) | Identify-only (untested; BTZE author evidence only) | Cached unexpired token + dedicated validated-session handler | Danalock / Salto |
| [FC SmartHome / Fingerchip BLE Locks](fc-smarthome-lock.md) | BLE (encrypted FC/FD) | Identify-only (untested) | Owner device record + dedicated session handler; read-only first | Fingerchip / Fingercrystal |
| [Slingbox (all models)](slingbox.md) | LAN (UDP 5004 discovery, TCP control + ASF stream) | Identify-only (untested; dedicated TEA/session handler) | Admin or guest password from the box's setup (medium) | Sling Media / DISH (servers shut down 2022-11-09) |
| [Anki Cozmo Robot](anki-cozmo.md) | WiFi (robot AP, UDP 5551) | Identify-only (untested; dedicated ARQ session handler) | Join the robot's AP; passphrase shown on its face (medium) | Anki / Digital Dream Labs (shutdown) |
| [Echelon Connect Bikes and Stride Treadmills](echelon-connect.md) | BLE | Identify-only (untested; pre-July-2025 firmware only; variant-safe handler required) | None needed (connect and subscribe) | Echelon (active; later firmware requires a server challenge) |
| [BowFlex SelectTech 560 Smart Dumbbells](bowflex-selecttech-560.md) | BLE | Identify-only (untested; formats and commands read from the app) | None needed (sensor works standalone); app-layer challenge unresolved (low) | BowFlex / Nautilus (Chapter 11 2024; app delisted) |
| [Fossil Hybrid HR / Gen 6 Hybrid (Skagen, Citizen CZ)](fossil-hybrid-hr.md) | BLE (AES-keyed session, encrypted file transfer) | Identify-only (untested) | Owner-exported 16-byte watch key (high) | Fossil (abandoned smartwatches) |
| [BGH Smart Control (Wi-Fi ACs and HPA-4911 kit)](bgh-smart-control.md) | WiFi (UDP 20910/20911) | Identify-only (untested; asynchronous climate-state handler required) | Setup AP join frame, then IR pairing and codec learning (medium) | BGH (cloud shut down 2025-12-31) |
| [Fujitsu FGLair Wi-Fi adapters (UTY-TFSXW1/TFSXZ1, Ayla)](fujitsu-fglair.md) | WiFi (HTTP 80 + module callbacks, AES/HMAC) | Identify-only (untested; needs an Ayla LAN-mode server and a cloud-fetched LAN key) | FGLair app (WPS or AC-UTY- AP), then LAN key fetched once from Ayla cloud (medium) | Fujitsu General (FGLair superseded by AIRSTAGE) |
| [Samsung legacy Wi-Fi air conditioners (Smart Air Conditioner era)](samsung-legacy-ac.md) | WiFi (TLS 1.0 line-XML on 2878; HTTPS REST on 8888) | Identify-only (untested; TLS 1.0 mutual-TLS handler required) | WPS or SMARTAIRCON AP, then token by powering the unit on within 30 s (medium) | Samsung (Smart Appliance service shut down 2026-12-01) |
| [Samsung Bespoke AI Laundry Combo (WD18DB8995BZT1 and the OCF-PKI generation)](samsung-bespoke-ai-laundry-combo.md) | WiFi (OCF: CoAP/DTLS, plaintext UDP 5683 + DTLS 5684/4915x); SmartThings cloud | Identify-only (untested; local control not open on this generation, blocking FW updates is) | Per-appliance OCF credential; community cert refused with unknown_ca (low) | Samsung Electronics |
| [Samsung SmartThings appliances (OCF local-control generation)](samsung-smartthings-ocf-appliances.md) | WiFi (OCF: CoAP/DTLS, plaintext UDP 5683 + per-unit DTLS) | Identify-only (untested); locally controllable via a community stack — `local_access` native | SmartThings onboarding, then local control by IP; fleet cert auto-obtained (medium) | Samsung Electronics |
| [Coway Airmega Wi-Fi Purifiers (local server)](coway-air-purifier-local.md) | WiFi (MQTT/TLS, fan-initiated; BLE or hotspot setup) | Identify-only (untested; dedicated fan-as-MQTT-client handler required) | BLE or hotspot setup pointed at an owner-run server (high) | Coway (active) |
| [GE Cync / C by GE Bluetooth lights, plugs and switches (Telink BLE mesh)](ge-cync-ble-mesh.md) | BLE (Telink mesh, AES session) | Identify-only (untested) | Owner-exported mesh name, password and node addresses; dedicated Telink handler (high) | GE Lighting / Savant (active) |
| [EcoFlow Power Stations (BLE)](ecoflow-ble.md) | BLE (ECDH + AES-128-CBC session) | Identify-only (untested) | Owner's account user ID, looked up once; dedicated session handler (high) | EcoFlow (active) |
| [Fitbit Aria FB201 (firmware v37)](fitbit-aria-fb201.md) | WiFi (scale-initiated cleartext HTTP) | Identify-only (capture-validated; untested here) | Scale-scoped DNS override + protocol-v3 replacement server; SoftAP/nonzero records community-only | Fitbit |
| [Fitbit Aria Air FB203 H01/A16](fitbit-aria-air-fb203.md) | BLE (vendor AES-CCM indication) | Identify-only (capture-backed; untested here) | Existing/fresh per-scale key + strict revision checks + dedicated authenticated-indication handler | Fitbit |
| [Oura Ring Gen3 and Ring 4](oura-ring.md) | BLE GATT (owner-key auth/history) | Identify-only (untested) | Existing owner key + BLE bond; dedicated authenticated sync handler | Oura Health Oy |
| [Nura Nuraphone (original over-ear)](nura-nuraphone.md) | Bluetooth Classic RFCOMM/SPP | Identify-only (untested) | Existing 16-byte key + Classic bond; dedicated encrypted-session handler | Nura Operations Pty Ltd |
| [Nest Learning Thermostat Gen 2 (NoLongerEvil v7 host server)](nest-learning-thermostat-gen2-nolongerevil.md) | WiFi (thermostat-initiated HTTP/JSON v7) | Identify-only (untested; read-only host profile) | Existing NLE network-layer modification + physical entry-key claim (reported) | Nest Labs (unsupported legacy generation) |
| [Google Clips Camera (GC-6013)](google-clips.md) | BLE (P-256 + AES-EAX) + Wi-Fi downloads | Spec Available (untested) | Pair after a factory reset (medium) | Google |
| [Samsung Gear VR Controller (SM-R324)](samsung-gear-vr-controller.md) | BLE | Spec Available (untested) | None needed (medium) | Samsung |
| [IKAWA Home Coffee Roaster](ikawa-home-roaster.md) | BLE (framed protobuf) | Spec Available (untested) | None needed (medium) | IKAWA |
| [Lockitron Bolt](lockitron-bolt.md) | BLE (HMAC-SHA1 + AES-CBC) | Spec Available (untested) | Needs the old access key (low) | Apigy / Chamberlain |
| [Tile Bluetooth Trackers](tile-trackers.md) | BLE (HMAC-SHA256 channel) | Spec Available (untested) | Needs each Tile's key from the account (medium) | Tile / Life360 |
| [Levi's Trucker Jacket with Jacquard by Google (2017)](levis-jacquard-jacket.md) | BLE | Spec Available (untested) | None needed (low) | Levi's / Google |
| [Martian Notifier (MN200)](martian-notifier.md) | Bluetooth Classic (vendor RFCOMM) | Spec Available (battery, version and clock; untested) | Pairing from the watch's menu (medium) | Martian Watches |
| [PulsePet GoBone](pulsepet-gobone.md) | BLE | Spec Available (untested) | None needed (low) | PulsePet |
| [Earin M-2 Earbuds](earin-m2.md) | BLE | Spec Available (untested) | None needed beyond headphone pairing (low) | Earin |
| [Cerevo XON SNOW-1 Snowboard Bindings](cerevo-xon-snow-1.md) | BLE | Spec Available (raw readings; untested) | None needed (low) | Cerevo |
| [BlueSmart mia 2 Baby Bottle Sleeve](bluesmart-mia-2.md) | BLE | Spec Available (untested) | None needed (low) | BlueSmart |
| [Nuheara IQbuds, IQbuds Boost and IQbuds2 MAX](nuheara-iqbuds.md) | Bluetooth Classic (RFCOMM, Qualcomm GAIA) | Spec Available (reading only; untested) | Headphone pairing (low) | Nuheara |
| [Kamado Joe iKamand](kamado-joe-ikamand.md) | WiFi (HTTP) | Spec Available (untested) | SoftAP (medium) | Kamado Joe / Desora |
| [SanDisk Connect Wireless Stick](sandisk-connect-wireless-stick.md) | WiFi (WebDAV) | Spec Available (untested) | Own access point (medium) | SanDisk / Western Digital |
| [Samsung SmartCam (SNH models)](samsung-smartcam-snh.md) | WiFi (HTTP Digest, RTSP) | Spec Available (untested) | SoftAP (medium) | Samsung Techwin / Hanwha Vision |
| [Plum Lightpad (P1000)](plum-lightpad.md) | WiFi (HTTPS + UDP + TCP) + BLE setup | Spec Available (untested) | Wi-Fi over BLE (medium) | Plum / Ube |
| [Sevenhugs Smart Remote (SR1A)](sevenhugs-smart-remote.md) | WiFi (HTTP, HomeKit-style encryption) | Identify-only (untested; dedicated handler required) | Code on its screen (medium) | Sevenhugs |
| [Airzone Air Conditioning (Local API)](airzone-local-api.md) | WiFi / Ethernet (HTTP, maker's Local API) | Spec Available (untested) | Installer or cloud app (low) | Airzone |
| [Grizzl-E Wi-Fi EV Chargers](grizzl-e-ev-charger.md) | WiFi (HTTP, read-only) | Spec Available (readings; untested) | Maker's manual (low) | United Chargers |
| [Autarco Solar Inverters (Modbus TCP)](autarco-inverter-modbus.md) | WiFi / Ethernet (Modbus TCP 502) | Spec Available (untested) | Stick already on the network (medium) | Autarco / Solis |
| [Flame Boss Controllers (200 to 500, EGG Genius)](flame-boss-controllers.md) | WiFi (MQTT on the controller) + BLE | Spec Available (untested) | Own access point (medium) | Flame Boss |
| [Tank Utility / Generac Propane Monitor](tank-utility-monitor.md) | WiFi (HTTP, sent by the monitor) | Identify-only (untested; needs your own server) | SoftAP and a DNS override (medium) | Tank Utility / Generac |
| [ActronConnect Module](actronconnect-module.md) | WiFi (HTTP, read-only) | Spec Available (readings; untested) | Module already on the network (low) | Actron Air |

## Not everything here was liberated

Almost every entry above is a reconstruction — somebody worked the protocol out
from captures, firmware or an app teardown. A few are not, and specs say which
they are in `device.openness`:

| Status | Means |
|---|---|
| `open_by_design` | Published protocol; third-party clients are the point. Read upstream, not us |
| `documented_api` | Official interface exists, product otherwise closed. Part cited, part reconstructed |
| `undocumented` | Nothing published. Our best reconstruction — the default here, and the usual case |
| `hostile` | Vendor actively fights third-party clients. Documented anyway; expect breakage |

[WLED](wled-controller.md) is the worked `open_by_design` example, and it is
here partly to keep the distinction honest: a registry framed around liberating
documentation should be able to say when there was nothing to liberate. See
[Reading a Device Spec](../api/spec-format.md) for the field.
