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
| [Ampler e-bike](ampler-ebike.md) | BLE | Spec Available (untested) | `ble_direct` (low) | Ampler Bikes |
| [Ankuoo NEO and NEO PRO](ankuoo-neo.md) | WiFi (encrypted UDP 80, BroadLink) | Spec Available (untested) | The plug's own network, from a program (medium) | Ankuoo (unsupported) |
| [APsystems ECU Solar Gateway](apsystems-ecu.md) | WiFi/Ethernet (TCP; HTTP and Modbus on some models) | Spec Available (untested) | Already-networked: none; new setup by Ethernet or the gateway's own Wi-Fi (medium) | APsystems |
| [ASUS routers and ZenWiFi mesh](asus-router.md) | WiFi/LAN (HTTP 80, HTTPS 8443) | Identify-only (untested) | Router's own admin login (medium) | ASUS |
| [Balboa bwa Wi-Fi Spa Module](balboa-spa.md) | Wi-Fi (TCP) | Spec Available (untested) | SoftAP (app or local message) | Balboa Water Group |
| [BeeWi Bluetooth Toys](beewi-bt-toys.md) | Bluetooth Classic RFCOMM/SPP | Spec Available (untested) | bt_classic_pairing (medium) | BeeWi (Voxland SARL) |
| [BlackVue Dashcams](blackvue-dashcam.md) | WiFi (HTTP, MJPEG) | Spec Available (untested) | Join the camera's WiFi (medium) | Pittasoft (BlackVue) |
| [Boogey Lights GEN1 LED Controllers](boogey-lights-gen1.md) | BLE | Spec Available (untested) | None required; `ble_direct` (low) | Boogey Inc. |
| [Boogey Lights GEN2 LED Controllers](boogey-lights-gen2.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Boogey Inc. |
| [Bosch / Siemens Home Connect Appliances](bosch-home-connect.md) | Wi-Fi | Identify-only (untested) | Home Connect app, then one sign-in to fetch the key | BSH |
| [BowFlex C6 / Schwinn IC4](bowflex-c6-schwinn-ic4.md) | BLE | Spec Available (untested) | `ble_direct` (high) | BowFlex (formerly Nautilus) |
| [BRAVEN Ready Speakers](braven-ready-speakers.md) | Bluetooth Classic | Identify-only (untested) | `bt_classic_pairing` (medium) | Braven (ZAGG) |
| [BRmesh Lights (BroadLink FastCon)](brmesh.md) | BLE (advertisements only) | Identify-only (untested) | BRmesh app (medium) | Various |
| [Brother ScanNCut](brother-scanncut.md) | None known (USB stick files) | Identify-only (untested) | None for a USB stick (medium) | Brother |
| [Daly Smart BMS](daly-bms.md) | BLE | Spec Available (untested) | None needed | Dongguan Daly Electronics |
| [Danfoss Eco Bluetooth Radiator Thermostat](danfoss-eco-ble.md) | BLE (XXTEA encrypted) | Spec Available (untested) | One button press to read the key (medium) | Danfoss (active) |
| [Davis AirLink 7210 Air Quality Sensor](davis-airlink.md) | WiFi (HTTP, maker's Local API) | Spec Available (untested) | WeatherLink app, or BLE provisioning read from the app (medium) | Davis Instruments |
| [Davis WeatherLink Live 6100](davis-weatherlink-live.md) | WiFi / Ethernet (HTTP + UDP, maker's Local API) | Spec Available (untested) | WeatherLink app, or BLE provisioning read from the app (medium) | Davis Instruments |
| [Decent Espresso DE1](decent-espresso-de1.md) | BLE | Spec Available (untested) | None needed; close the tablet app first | Decent Espresso |
| [De'Longhi Coffee Link machines](delonghi-coffee-link.md) | BLE | Spec Available (untested) | None needed; close Coffee Link first | De'Longhi |
| [DiFluid Microbalance](difluid-microbalance.md) | BLE | Spec Available (untested) | None needed | DiFluid |
| [DiFluid R2 Extract](difluid-r2-extract.md) | BLE | Spec Available (untested) | None needed | DiFluid |
| [Drayton Wiser Heating Hub](drayton-wiser.md) | WiFi (HTTP, JSON) | Spec Available (untested) | Read the hub's secret once (medium) | Drayton / Schneider Electric (active) |
| [Dreem 2 EEG Headband](dreem-2-headband.md) | BLE / Wi-Fi | Identify-only (untested) | Unknown; start-up writes needed | Dreem / Beacon Biosignals (ended) |
| [Ecowitt Wi-Fi Weather Gateways (GW1000 to GW3000)](ecowitt-gateways.md) | WiFi (HTTP JSON, TCP 45000, UDP search) | Spec Available (untested) | The gateway's own web page over SoftAP (medium) | Ecowitt (Fine Offset) |
| [EPEVER Solar Charge Controller (built-in Bluetooth)](epever.md) | BLE | Spec Available (untested) | None needed | EPEVER |
| [eufy Security](eufy-security.md) | WiFi (local protocol not worked out) | Identify-only (untested) | cloud_account (low) | Anker (eufy) |
| [Fellow Stagg EKG Pro](fellow-stagg-ekg-pro.md) | Wi-Fi | Spec Available (untested) | Wi-Fi from the kettle menu and the Fellow app | Fellow |
| [Fellow Stagg EKG+](fellow-stagg-ekg.md) | BLE | Spec Available (untested) | None needed; switch on Bluetooth at the knob | Fellow |
| [FlightScope Mevo Gen2](flightscope-mevo-gen2.md) | Wi-Fi | Spec Available (untested) | `none` (medium) | FlightScope |
| [Gametel Bluetooth Gamepad](gametel-gamepad.md) | Bluetooth Classic RFCOMM/SPP | Identify-only (untested) | bt_classic_pairing (medium) | Fructel AB |
| [Gardena Bluetooth Watering Devices](gardena-bluetooth.md) | BLE | Spec Available (untested) | Pairing mode after inserting the battery (medium) | GARDENA / Husqvarna (active) |
| [Garmin Varia rear radar](garmin-varia.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Garmin |
| [GE Cync / C by GE Wi-Fi (local server)](ge-cync-xlink-wifi.md) | WiFi (TLS on TCP 23779, device calls out) | Identify-only (untested) | Cync app, then a DNS change (medium) | GE Lighting (Savant) |
| [Gecko in.touch 2 Spa Controller](gecko-spa.md) | LAN (UDP) | Spec Available (untested) | Wired to the router | Gecko Alliance |
| [Goal Zero Alta Portable Fridge](goal-zero-alta-fridge.md) | BLE | Spec Available (untested) | None known; a bind command may be needed (low) | Goal Zero |
| [Goal Zero Yeti Power Station](goal-zero-yeti.md) | WiFi (HTTP) and BLE | Spec Available (untested) | None needed over its own Wi-Fi; home network setup in the app (medium) | Goal Zero |
| [GoodWe Inverter](goodwe-inverter.md) | WiFi/Ethernet (UDP, Modbus TCP) | Spec Available (untested) | Already-networked: none; new setup over the dongle's own Wi-Fi, Bluetooth or cable (medium) | GoodWe |
| [GoPoint BT1 OBD-II Adapter](gopoint-bt1.md) | Bluetooth Classic | Identify-only (untested) | `bt_classic_pairing` (low) | GoPoint Technology |
| [Green Throttle Atlas Controller](green-throttle-atlas.md) | Bluetooth Classic RFCOMM/SPP | Identify-only (untested) | bt_classic_pairing (low) | Green Throttle Games |
| [Hatch Rest (1st Generation)](hatch-rest.md) | BLE | Spec Available (untested) | None needed (connect and write) | Hatch (active) |
| [Horizon Fitness treadmill / bike](horizon-fitness-equipment.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Horizon Fitness (Johnson Health Tech) |
| [Hoymiles DTU and HMS-W Microinverter](hoymiles-dtu.md) | WiFi/Ethernet (TCP; Modbus on DTU-Plus) | Spec Available (untested) | Already-networked: none; new setup over the device's own Wi-Fi or by cable (medium) | Hoymiles |
| [ION iCade Controllers](icade-controllers.md) | Bluetooth Classic HID | Identify-only (untested) | bt_classic_pairing (medium) | ION Audio |
| [Imou Cameras](imou-camera.md) | WiFi + BLE set-up | Spec Available (untested) | Imou Life app, or BLE provisioning read from the app (medium) | Imou (Dahua) |
| [Intex PureSpa Wi-Fi Hot Tub](intex-spa.md) | Wi-Fi (TCP) | Spec Available (untested) | SmartConfig (ESP-Touch) | Intex |
| [IQAir AirVisual Pro](iqair-airvisual-pro.md) | WiFi (SMB file share) | Identify-only (untested) | On the monitor's screen (low) | IQAir |
| [JK-BMS (Jikong Smart BMS)](jk-bms.md) | BLE | Spec Available (untested) | None needed | Chengdu Jikong Technology |
| [JURA Smart Connect](jura-smart-connect.md) | BLE | Identify-only (untested) | Plug in the module; optional PIN | JURA |
| [Kano Motion Sensor Kit](kano-4sb.md) | BLE GATT | Spec Available (untested) | ble_direct (medium) | Kano Computing |
| [Kestrel 4500 BT (4000-series Bluetooth)](kestrel-4500bt.md) | Bluetooth Classic (serial text) | Spec Available (untested) | Bluetooth Classic pairing, PIN on the meter's screen (medium) | Nielsen-Kellerman (discontinued series) |
| [Kinetic inRide / Smart Control](kinetic-inride.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Kinetic by Kurt (Kurt Manufacturing) |
| [LaMetric TIME](lametric-time.md) | WiFi (HTTP 8080, HTTPS 4343) | Spec Available (untested) | Vendor app, then an API key (medium) | LaMetric |
| [Lascar EasyLog EL-BT-2](lascar-el-bt-2.md) | Bluetooth Classic (SPP) | Spec Available (untested) | Bluetooth Classic pairing, code 1234 (medium) | Lascar Electronics (discontinued model) |
| [Lennox iComfort S30, E30 and S40 Thermostat](lennox-icomfort.md) | WiFi (HTTPS, JSON long poll) | Spec Available (untested) | Join Wi-Fi on the thermostat's screen (medium) | Lennox (active) |
| [Libratone Zipp and Zipp Mini](libratone-zipp.md) | Wi-Fi | Identify-only (untested) | `softap_http` or the app (medium) | Libratone |
| [OneTouch Select Plus Flex Glucose Meter](lifescan-onetouch-select-plus-flex.md) | BLE | Spec Available (untested) | Pair with the six-digit PIN on the meter | LifeScan (active) |
| [IKEA IDÅSEN and LINAK Bluetooth Desks](linak-idasen.md) | BLE | Spec Available (untested) | `ble_direct`, pair with the panel button (medium) | LINAK |
| [LiTime Bluetooth Battery](litime-bluetooth-battery.md) | BLE | Spec Available (untested) | None needed | LiTime |
| [MEATER 2 Plus / MEATER Pro probe](meater-2-plus.md) | BLE | Spec Available (untested) | None needed; close the app first | Apption Labs |
| [MEATER / MEATER+ probe](meater-probe.md) | BLE | Spec Available (untested) | None needed; close the app and Block first | Apption Labs |
| [Melnor and Eden Bluetooth Water Timers](melnor-bluetooth.md) | BLE | Spec Available (untested) | None; connect directly (medium) | Melnor / Eden (active) |
| [MetaWatch Strata and Frame (SW12)](metawatch-sw12.md) | Bluetooth Classic (serial port) | Spec Available (untested) | Bluetooth on in the menu, code 0000 (high) | MetaWatch |
| [Microsoft Band and Band 2](microsoft-band.md) | Bluetooth Classic (vendor RFCOMM) | Identify-only (untested) | Only a Band already set up (low) | Microsoft |
| [Mitsubishi Electric kumo cloud Wi-Fi Adapter](mitsubishi-kumo.md) | WiFi (HTTP, JSON + token) | Spec Available (untested) | Fetch two secrets once from the kumo cloud account (medium) | Mitsubishi Electric / METUS (active) |
| [MOGA Controllers](moga-controllers.md) | Bluetooth Classic RFCOMM/SPP | Identify-only (untested) | bt_classic_pairing (medium) | PowerA (BD&A) |
| [Motionblinds Bluetooth Blind Motors](motionblinds.md) | BLE (AES, shared key) | Spec Available (untested) | None; connect directly (medium) | Coulisse / Motionblinds (active) |
| [Motiv Ring](motiv-ring.md) | Bluetooth Low Energy | Identify-only (untested) | Charger and app session (low) | Motiv |
| [myCOOLMAN MCMR Portable Fridge](mycoolman-mcmr-fridge.md) | BLE | Spec Available (untested) | Three-character code from the display | myCOOLMAN |
| [NEEO Brain](neeo-brain.md) | WiFi (HTTP, port 3000) | Identify-only (untested) | Vendor app, cloud closed; keep a configured unit (low) | NEEO / Control4 |
| [Nest Protect (2nd generation)](nest-protect.md) | BLE | Identify-only (untested) | `cloud_account` (low); scanning needs nothing | Nest Labs (Google) |
| [NeuroMetrix Quell / Quell 2.0](neurometrix-quell.md) | BLE | Spec Available (untested) | Needs the unit's serial number for the byte rotation | NeuroMetrix (discontinued) |
| [OUYA Game Controller](ouya-controller.md) | Bluetooth Classic HID | Identify-only (untested) | bt_classic_pairing (medium) | OUYA Inc. (later Razer) |
| [Owlet Smart Sock 2](owlet-smart-sock-2.md) | BLE advertisements | Identify-only (untested) | None needed (passive scan) | Owlet (support ended 2025) |
| [Parrot Flower Power](parrot-flower-power.md) | BLE | Spec Available (untested) | None required; `ble_direct` (medium) | Parrot |
| [Parrot Minidrones (Bluetooth LE)](parrot-minidrones.md) | BLE GATT | Spec Available (untested) | ble_direct (medium) | Parrot SA |
| [PETKIT Eversweet Fountains](petkit-eversweet.md) | BLE | Spec Available (untested) | Log in with the fountain's stored secret | PETKIT (active) |
| [Philips Sonicare Toothbrushes](philips-sonicare.md) | BLE | Spec Available (untested) | Wake the handle; some models need a Bluetooth bond | Philips (active) |
| [pHin Smart Water Monitor](phin-pool-monitor.md) | BLE | Spec Available (untested) | None (listen to adverts) | ConnectedYard (Hayward), shut down |
| [Pit Boss Smart Pellet Grills](pit-boss-grills.md) | BLE (HTTP on some) | Identify-only (untested) | None needed for Bluetooth; optional grill password | Dansons |
| [MIPOW PLAYBULB (BTL200, BTL201, BTL300 and others)](playbulb.md) | BLE (GATT) | Spec Available (untested) | Connect directly, no pairing (high) | MIPOW |
| [Polaroid Instant Cameras (OneStep+, Now+, I-2, Flip)](polaroid-instant-cameras.md) | BLE | Spec Available (untested) | None needed (medium) | Polaroid |
| [Polaroid Zip](polaroid-zip.md) | Bluetooth Classic (SPP and OBEX push) | Spec Available (untested) | bt_classic_pairing (low) | Polaroid (abandoned) |
| [Qstarz BT-Q1000X](qstarz-bt-q1000x.md) | Bluetooth Classic (SPP, NMEA) | Spec Available (untested) | bt_classic_pairing, code 0000 (medium) | Qstarz |
| [Rain Bird Wi-Fi Irrigation Controllers (LNK, LNK2)](rain-bird.md) | WiFi (HTTP / HTTPS, JSON-RPC, AES) | Spec Available (untested) | Vendor app once, then the controller password (medium) | Rain Bird (active) |
| [Rainforest Automation EAGLE-200](rainforest-eagle-200.md) | WiFi/Ethernet (HTTP) | Spec Available (untested) | Already-networked: codes from the label; new setup by cable or a setup page (medium) | Rainforest Automation |
| [Ray-Ban Meta Gen 2](ray-ban-meta-gen2.md) | BLE (L2CAP) + WiFi | Identify-only (untested) | cloud_account, one Meta login (medium) | Meta / EssilorLuxottica |
| [Recon Instruments Snow2](recon-snow2-hud.md) | Bluetooth Classic | Identify-only (untested) | `bt_classic_pairing` (low) | Recon Instruments (Intel) |
| [Renpho and QN-Scale Body Scales](renpho-qn-scale.md) | BLE | Spec Available (untested) | None needed (step on, then connect) | Renpho and rebadges (active) |
| [Roca In-Wash Shower Toilet](roca-inwash-toilet.md) | BLE | Identify-only (untested) | `ble_direct` (low); login needs a constant not printed here | Roca |
| [ROLI Blocks](roli-blocks.md) | BLE-MIDI / USB MIDI | Identify-only (untested) | ble_direct (medium) | ROLI (now Luminary ROLI) |
| [Schlage Sense Pro](schlage-sense-pro.md) | Matter over Thread (BLE commissioning) | Identify-only (untested) | Matter controller (medium) | Schlage |
| [Seplos BMS V2](seplos-bms-v2.md) | BLE | Spec Available (untested) | None needed | Seplos |
| [Seplos BMS 3.0 (V3)](seplos-bms-v3.md) | BLE | Spec Available (untested) | None needed | Seplos |
| [Shelly relays, rollers, lights and meters](shelly.md) | WiFi (HTTP REST on Gen1, JSON-RPC on Gen2+) | Spec Available (untested) | Open setup network, local API (medium) | Shelly Europe |
| [Sleep Number Smart Bed (SleepIQ)](sleep-number-sleepiq.md) | BLE | Spec Available (untested) | Bond and read the session (newer) or bind (older) | Sleep Number (active) |
| [SMA Inverter (WebConnect)](sma-webconnect.md) | WiFi/Ethernet (HTTPS; Modbus TCP) | Spec Available (untested) | Already-networked: User or Installer password; new setup over the inverter's own Wi-Fi (medium) | SMA Solar Technology |
| [Somfy myLink](somfy-mylink.md) | WiFi (JSON over TCP 44100) to RTS 433.42 MHz | Spec Available (untested) | Vendor app over the bridge's own network (medium) | Somfy |
| [Sonos speakers, soundbars and amplifiers](sonos.md) | WiFi/LAN (UPnP SOAP 1400, JSON API 1443) | Spec Available (untested) | Vendor app and account (low) | Sonos |
| [Sony Ericsson LiveView (MN800)](sony-ericsson-liveview.md) | Bluetooth Classic (serial port) | Identify-only (untested) | Hold power from off, code 0000 (high) | Sony Ericsson |
| [Sony SmartWatch 2 (SW2)](sony-smartwatch-sw2.md) | Bluetooth Classic (vendor RFCOMM) | Identify-only (untested) | Pair from the phone (medium) | Sony |
| [Sphero (original, Bluetooth Classic)](sphero-classic.md) | Bluetooth Classic RFCOMM/SPP | Spec Available (untested) | bt_classic_pairing (medium) | Sphero, Inc. (formerly Orbotix) |
| [Suunto Watches (Ambit, Traverse, Spartan and newer)](suunto-watch.md) | USB and Bluetooth Low Energy | Identify-only (untested) | Pair from the watch's menu with a code (medium) | Suunto |
| [Swimmo Swimming Watch](swimmo-watch.md) | Bluetooth Low Energy | Identify-only (untested) | Connect and send a password string (low) | Swimmo |
| [Tesla Wall Connector Gen 3](tesla-wall-connector.md) | WiFi (HTTP) | Spec Available (untested) | None needed for reading; new setup over the charger's own Wi-Fi (medium) | Tesla |
| [Trace Snow and Surf Tracker](trace-snow-tracker.md) | BLE | Identify-only (untested) | None required; `ble_direct` (low) | AlpineReplay (Trace) |
| [TrackR bravo and pixel](trackr-bravo-pixel.md) | BLE | Spec Available (untested) | None needed (medium) | TrackR (shut down) |
| [Tractive MOTION Pet Activity Tracker](tractive-motion.md) | BLE | Spec Available (untested) | Hold the button 3 s, then connect | Tractive (withdrawn) |
| [Vestaboard (Flagship and Note)](vestaboard.md) | WiFi (HTTP, port 7000) | Spec Available (untested) | Vendor app, then a token by email (medium) | Vestaboard |
| [Wahoo KICKR Headwind](wahoo-kickr-headwind.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Wahoo Fitness |
| [Wallbox Pulsar Plus and Pulsar MAX](wallbox-pulsar.md) | BLE | Spec Available (untested) | Six-digit PIN from the app on newer units (low) | Wallbox |
| [Wink Hub and Wink Hub 2](wink-hub.md) | WiFi/LAN (HTTPS, cloud-made token), BLE setup on Hub 2 | Identify-only (untested) | Needs a claim code from the Wink cloud (low) | Wink |
| [Withings Steel HR](withings-steel-hr.md) | Bluetooth Low Energy | Identify-only (untested) | Side button, then pair with a code (medium) | Withings |
| [WowWee MiP](wowwee-mip.md) | BLE GATT | Spec Available (untested) | ble_direct (medium) | WowWee |
| [Zwift Click / Play / Ride controllers](zwift-controllers.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Zwift |
| [Aiper pool robot](aiper-pool-robot.md) | BLE + AWS IoT | Spec Available (untested) | BLE (ECDH on AES models); account for cloud | Aiper |
| [Amazon Echo Dot](amazon-echo-dot.md) | WiFi (HTTP in setup mode) | Identify-only (untested) | Alexa app and account (medium) | Amazon |
| [AirPlay receivers (RAOP)](apple-airplay-raop.md) | Wi-Fi/Ethernet, mDNS and RTSP | Identify-only (untested) | None, it announces itself (medium) | Apple and others (active) |
| [ATC_BLE_OEPL E-Paper Tag Firmware](atc-ble-oepl.md) | BLE | Spec Available (untested) | Community firmware (medium) | OpenEPaperLink community |
| [Atmotube PRO 2](atmotube-pro-2.md) | BLE (GATT, MCUmgr) | Spec Available (untested) | None needed (medium) | ATMO (Atmotube) (active) |
| [Atmotube PRO and PLUS](atmotube-pro.md) | BLE (advertisement and GATT) | Spec Available (untested) | None needed (medium) | ATMO (Atmotube) (active) |
| [Aura Digital Frame](aura-digital-frame.md) | BLE for setup, cloud | Identify-only (untested) | Aura app | Aura Home |
| [AVM FRITZ!Box](avm-fritzbox.md) | WiFi (HTTP XML and JSON, TR-064) | Spec Available (untested) | Web page, then a FRITZ!Box user (medium) | AVM (active) |
| [AwoX SmartLIGHT / EGLO connect](awox-eglo-connect.md) | BLE (Telink mesh, encrypted) | Identify-only (untested) | Mesh values from the AwoX account, or reset (medium) | AwoX / EGLO (active) |
| [Baseus Security X1 Pro](baseus-x1-pro.md) | Wi-Fi, PPPP over UDP with a private frame | Spec Available (untested) | Vendor app and cloud account (low) | Baseus (active) |
| [Beyond Power VOLTRA I](beyond-power-voltra.md) | BLE | Spec Available (untested) | None needed; ~5 s handshake after connect | Beyond Power |
| [Blipblox](blipblox.md) | USB serial and MIDI | Spec Available (untested) | None, plug in the cable (medium) | Playtime Engineering (active) |
| [Brivo Mobile Pass](brivo-mobile-key.md) | BLE (per-vendor reader services) | Identify-only (untested) | Cloud-issued mobile pass (low) | Brivo (active) |
| [Broadlink RM4 Universal Remotes](broadlink-rm4.md) | WiFi (UDP 80, AES) | Spec Available (untested) | Reset button, then one Wi-Fi packet or the vendor app (medium) | Hangzhou BroadLink Technology (active) |
| [BWT pool robot](bwt-pool-robot.md) | BLE (Tuya) | Identify-only (untested) | Tuya BLE pairing (cloud-issued local key) | BWT Holding GmbH / Tuya |
| [Cambridge Audio StreamMagic](cambridge-audio-streammagic.md) | Wi-Fi/Ethernet, HTTP and WebSocket on port 80 | Spec Available (untested) | Ethernet, access point or Bluetooth (medium) | Cambridge Audio (active) |
| [Canary Camera](canary-camera.md) | BLE for setup, cloud | Identify-only (untested) | Canary app | Canary Connect |
| [Carrier Infinity / Bryant Evolution](carrier-infinity.md) | RS-485 bus, RS-232 through a SAM | Spec Available (untested) | RS-485 adapter on A, B, C | Carrier |
| [Casio Bluetooth watches](casio-watches.md) | BLE | Spec Available (untested) | Hold the connect button | Casio |
| [Cielo Breez / MRCOOL SmartHVAC](cielo-mrcool-smarthvac.md) | BLE (text lines) | Spec Available (untested) | Six-digit PIN or Wi-Fi setup | Cielo WiGle |
| [Colmi / Yawell smart rings](colmi-yawell-rings.md) | BLE | Spec Available (untested) | No pairing | Colmi / Yawell |
| [COROS PACE 3](coros-pace-3.md) | BLE | Spec Available (untested) | No pairing seen | COROS |
| [De'Longhi Pinguino Bluetooth Remote](delonghi-pinguino-ble-remote.md) | BLE (HID, client acts as the remote) | Spec Available (untested) | Hold MODE, bond | De'Longhi |
| [Dexcom G7](dexcom-g7.md) | BLE (authenticated) | Identify-only (untested) | Vendor app (low) | Dexcom (active) |
| [DJI Osmo Action / Osmo 360](dji-osmo.md) | BLE | Spec Available (untested) | Accept on the camera's screen | DJI |
| [DYMO LabelWriter 550 and 5XL](dymo-labelwriter-550.md) | USB and LAN | Identify-only (untested) | Network cable (medium) | DYMO (Newell Brands) |
| [ECHONET Lite node](echonet-lite.md) | UDP 3610 (ECHONET Lite, multicast) | Spec Available (untested) | None; local multicast, no auth (medium) | ECHONET Consortium (active) |
| [Elegoo 3D Printer (SDCP)](elegoo-sdcp-printer.md) | WiFi (WebSocket, UDP) | Spec Available (untested) | On the printer's screen (medium) | Elegoo |
| [eQ-3 MAX! Cube LAN Gateway](eq3-max-cube.md) | LAN (TCP 62910, UDP 23272) | Spec Available (untested) | Wired Ethernet, no password | eQ-3 |
| [Escea Network Gas Fireplace](escea-fireplace.md) | Wi-Fi/LAN (UDP 3300) | Spec Available (untested) | Wired Ethernet, no password | Escea |
| [eufy Smart Scale T9140](eufy-t9140-scale.md) | BLE | Spec Available (untested) | None needed (low) | eufy (Anker Innovations) (active) |
| [eufy Ear Thermometer T9170](eufy-t9170-thermometer.md) | BLE | Spec Available (untested) | None needed (low) | eufy (Anker Innovations) (active) |
| [eufy Blood Pressure Monitor T9201](eufy-t9201-blood-pressure.md) | BLE | Spec Available (untested) | None needed (low) | eufy (Anker Innovations) (active) |
| [EyezOn EnvisaLink](eyezon-envisalink.md) | WiFi (TCP 4025 TPI, DSC/Vista/UNO) | Spec Available (untested) | Commissioned on the EyezOn portal; local after (medium) | Envisacor / EyezOn (active) |
| [EZVIZ Camera](ezviz-camera.md) | Wi-Fi (RTSP), BLE for setup | Spec Available (untested) | EZVIZ app | EZVIZ (Hikvision) |
| [Fender Tone Master Pro](fender-tone-master-pro.md) | Bluetooth LE, framed protocol buffers | Spec Available (untested) | Turn on Bluetooth in the menu (medium) | Fender (active) |
| [Fermob Connected Lamps (Linkio)](fermob-linkio-lamps.md) | BLE (Linkio, scrambled) | Identify-only (untested) | Connect and exchange keys (medium) | Fermob (active) |
| [Flywheel Home Bike](flywheel-home-bike.md) | BLE | Spec Available (untested) | None needed (BLE) | Flywheel Sports / Life Fitness (ICG) |
| [Furrion Chill App Thermostat](furrion-rv.md) | BLE (probably Tuya) | Identify-only (untested) | Furrion Control app, hold SLEEP/APP | Furrion (Lippert) |
| [Futurehome Charge (EV charger)](futurehome-charge.md) | BLE (config) + OCPP 1.6-J | Identify-only (untested) | BLE config with encrypted bond (low) | Futurehome (active) |
| [Garmin watches and trackers](garmin-wearables.md) | BLE | Identify-only (untested) | Pair from the watch menu | Garmin |
| [GE iTwinkle Lights (Wi-Fi)](ge-itwinkle-wifi.md) | WiFi (UDP text) | Identify-only (untested) | Join the box's own network (low) | GE (unsupported) |
| [GE iTwinkle Lights (Bluetooth)](ge-itwinkle.md) | Bluetooth Classic RFCOMM/SPP | Spec Available (untested) | Bluetooth pairing (medium) | GE (unsupported) |
| [Gicisky E-Paper Tag](gicisky-esl.md) | BLE | Spec Available (untested) | None (medium) | PickSmart (Gicisky) |
| [Glowforge with ForgeFIRM](glowforge-forgefirm.md) | WiFi (HTTPS, Grbl on TCP) | Spec Available (untested) | Community firmware (medium) | Glowforge |
| [Google Wifi and OnHub](google-wifi-onhub.md) | WiFi (HTTP JSON) | Spec Available (untested) | Google Home app and account (medium) | Google (active) |
| [homerunPET Wi-Fi Appliances](homerunpet-appliances.md) | BLE setup, then vendor cloud | Identify-only (untested) | Vendor app (low) | homerunPET (active) |
| [Huawei SUN2000 Inverter and LUNA2000 Battery](huawei-sun2000.md) | Modbus TCP (502, 6607) | Spec Available (untested) | Modbus TCP switched on in the installer app (medium) | Huawei (active) |
| [Huawei Watch Fit 4](huawei-watch-fit-4.md) | Bluetooth Classic (RFCOMM) | Identify-only (untested) | Pair, then key exchange | Huawei |
| [Hubspace (Afero) Fans, Lights and Plugs](hubspace-afero.md) | UART (on-board), cloud | Identify-only (untested) | Replace the radio module (low) | Afero / The Home Depot (active) |
| [IAMMETER Wi-Fi Energy Meter](iammeter-energy.md) | WiFi (HTTP, MQTT, Modbus TCP) | Spec Available (untested) | The meter's own hotspot and web page (medium) | IAMMETER (active) |
| [iFit / FitPro cardio equipment](ifit-fitpro.md) | BLE | Spec Available (untested) | None needed; security unlock gates some writes | iFIT (ICON Health & Fitness) |
| [iFreqTech WM500 Speaker Microphone](ifreqtech-wm500.md) | Bluetooth Classic | Identify-only (untested) | Pair with the radio adapter (medium) | Quanzhou KST Electronics |
| [IKEA DIRIGERA Hub](ikea-dirigera.md) | WiFi (HTTPS JSON, WebSocket) | Spec Available (untested) | Press the hub's button (medium) | IKEA (active) |
| [Jibo Social Robot](jibo-robot.md) | WiFi (WebSocket) | Spec Available (untested) | Community server (low) | Jibo Inc. |
| [Lenovo Watch 9 and Watch X](lenovo-hybrid-watches.md) | BLE | Spec Available (untested) | Shake or press to confirm | Lenovo |
| [LG NetCast Smart TV](lg-netcast.md) | WiFi (HTTP XML) | Spec Available (untested) | TV menu, then a six digit key on screen (medium) | LG (unsupported) |
| [LG soundbars](lg-soundbar.md) | Wi-Fi TCP 9741 (encrypted JSON) or Bluetooth serial | Spec Available (untested) | Bluetooth LE or access point (medium) | LG Electronics (active) |
| [LG ThinQ Appliances](lg-thinq.md) | WiFi, BLE (cloud control) | Identify-only (untested) | LG ThinQ app and account (low) | LG |
| [Linksys Velop Mesh Wi-Fi](linksys-velop.md) | WiFi (HTTP JSON, JNAP) | Spec Available (untested) | Linksys app over Bluetooth, then the admin password (medium) | Linksys (active) |
| [Loops Lab Loopstage](loops-lab.md) | BLE | Identify-only (untested) | No pairing seen | Loops Lab |
| [Lume Cube Lume Control Lights](lume-control-mesh-lights.md) | BLE (Bluetooth Mesh, maker messages) | Identify-only (untested) | Bluetooth Mesh provisioning (medium) | Lume Cube (active) |
| [Lume Cube RGB Panel Pro](lume-cube-panel-pro.md) | BLE (Telink mesh, encrypted) | Identify-only (untested) | Log in with the mesh name and password (medium) | Lume Cube (active) |
| [Lume Cube 1.0 / 2.0 / Air](lume-cube.md) | BLE | Spec Available (untested) | None (medium) | Lume Cube (active) |
| [Kuri Home Robot](mayfield-kuri.md) | BLE for setup, then WiFi | Spec Available (untested) | BLE Wi-Fi provisioning (medium) | Mayfield Robotics |
| [Mellow Sous Vide Cooker](mellow-sous-vide.md) | WiFi (vendor cloud, dead) | Identify-only (untested) | Screen flash, no longer completes (medium) | Mellow Inc (shut down) |
| [Melnor RainCloud Water Timer Hub](melnor-raincloud.md) | LAN (WebSocket and HTTP, client is the server) | Spec Available (untested) | DNS redirect to your own server | Melnor |
| [Microsoft Xbox Console (SmartGlass)](microsoft-xbox-smartglass.md) | WiFi (UDP) | Spec Available (untested) | On the TV or in the Xbox app (medium) | Microsoft |
| [Mill Gen 3 Wi-Fi Heaters and Socket](mill-heat.md) | Wi-Fi/LAN (HTTP JSON) | Spec Available (untested) | Local API option, optional API key | Mill International |
| [Muse headbands](muse-headband.md) | BLE | Spec Available (untested) | No pairing | InteraXon |
| [Nixplay Photo Frame](nixplay-frame.md) | Wi-Fi, cloud | Identify-only (untested) | On the frame | Nixplay |
| [Nokē Bluetooth Smart Padlock](noke-padlock.md) | BLE (vendor GATT, AES session) | Spec Available (untested) | Account + cloud enrolment; unlock cloud-gated (medium) | Nokē / Fuz Designs (abandoned) |
| [CMF Buds 2a](nothing-cmf-buds.md) | Bluetooth Classic serial (RFCOMM), private service | Spec Available (untested) | Bluetooth pairing (medium) | Nothing Technology (active) |
| [Novatek Dashcam](novatek-dashcam.md) | Wi-Fi (HTTP, RTSP) | Spec Available (untested) | Camera's own Wi-Fi | Many brands (Novatek chip) |
| [OpenEPaperLink Access Point](openepaperlink-ap.md) | WiFi (HTTP and WebSocket) | Spec Available (untested) | SoftAP web page (medium) | OpenEPaperLink community |
| [Paradox alarm (IP150/PCS module)](paradox-ip-module.md) | WiFi (TCP 10000 Neware-IP, AES-256-ECB) | Identify-only (untested) | Module password + user code on the LAN (medium) | Paradox Security Systems (active) |
| [PETKIT Bluetooth Accessories](petkit-ble-accessories.md) | BLE (framed, app-layer login) | Spec Available (untested) | None needed; an app-owned unit needs its secret (low) | PETKIT (active) |
| [PETKIT Wi-Fi Feeders and Litter Boxes](petkit-wifi-appliances.md) | BLE setup, then vendor cloud | Identify-only (untested) | Vendor app (low) | PETKIT (active) |
| [Phomemo Label Printers](phomemo-label-printers.md) | Bluetooth Classic | Spec Available (untested) | Bluetooth pairing (medium) | Zhuhai Quin Technology |
| [Poshiji PSJ E-Paper Tag](poshiji-esl.md) | BLE | Spec Available (untested) | None (medium) | Poshiji |
| [PowerUp 3.0 Paper Airplane](powerup-3-paper-airplane.md) | BLE | Spec Available (untested) | None (medium) | TailorToys |
| [PPPP / P2P Camera](pppp-p2p-camera.md) | Wi-Fi (UDP) | Spec Available (untested) | Vendor app | Many brands |
| [Pure Electric scooter](pure-electric-scooter.md) | BLE | Spec Available (untested) | None on the wire; PIN lock exists | Pure Electric |
| [Qingping on a Private MQTT Broker](qingping-private-mqtt.md) | WiFi (MQTT) | Spec Available (untested) | Vendor developer site once, then your broker (medium) | Qingping (Cleargrass) (active) |
| [Rademacher HomePilot / SmartHome Box](rademacher-homepilot.md) | WiFi (HTTP, salted-SHA256 login) | Spec Available (untested) | On the LAN, no setup if networked (medium) | Rademacher (active) |
| [Ring Doorbell, Camera and Chime](ring-doorbell.md) | BLE for setup, cloud | Identify-only (untested) | Ring app | Ring (Amazon) |
| [Rokid Glasses](rokid-glasses.md) | BLE, Bluetooth Classic, Wi-Fi Direct | Identify-only (untested) | Vendor app or SDK | Rokid |
| [Ryze Tello](ryze-tello.md) | Wi-Fi (UDP) | Spec Available (untested) | Drone's own Wi-Fi | Ryze / DJI |
| [Salus iT600 Smart Home Gateway](salus-it600.md) | Wi-Fi/LAN (encrypted HTTP JSON) | Spec Available (untested) | EUID from the label, local mode on | Salus Controls |
| [SENEC.Home V2.1 / V3 Battery](senec-home-v3.md) | WiFi/LAN (HTTPS) | Spec Available (untested) | None for readings; a portal-approved token for port 4424 (medium) | SENEC (active) |
| [SkyBell Chime](skybell-chime.md) | Wi-Fi (UDP search, HTTP) | Spec Available (untested) | SkyBell app | SkyBell |
| [SkyBell Video Doorbell](skybell-doorbell.md) | Wi-Fi (HTTP or CoAP in setup) | Spec Available (untested) | SkyBell app | SkyBell |
| [Somfy Bluetooth motor](somfy-ble-motor.md) | BLE (vendor GATT, PIN + ECDH) | Identify-only (untested) | Pair with PIN; encrypted auth (low) | Somfy (active) |
| [Sony 1000X headphones](sony-headphones-mdr.md) | Bluetooth Classic serial (RFCOMM), private service | Spec Available (untested) | Bluetooth pairing (medium) | Sony (active) |
| [Sony PlayStation 4 (Second Screen)](sony-ps4-second-screen.md) | WiFi (UDP, encrypted TCP) | Spec Available (untested) | Console menu, then PIN and a PSN credential (medium) | Sony |
| [SPAN Panel (MAIN 32)](span-panel.md) | WiFi/LAN (MQTT over TLS, REST) | Spec Available (untested) | Door switch or passphrase, then register (medium) | SPAN (active) |
| [Starlink Dish and Router](starlink-dish.md) | LAN (gRPC) | Spec Available (untested) | Starlink app (medium); local control needs no account | SpaceX |
| [SteelSeries Free](steelseries-free.md) | Bluetooth Classic HID (gamepad or iCade keyboard) | Identify-only (untested) | Bluetooth pairing, code 0000 if asked (medium) | SteelSeries (abandoned) |
| [Sungrow Inverter with WiNet-S / WiNet-S2](sungrow-winet.md) | Modbus TCP (502) | Spec Available (untested) | Ethernet with DHCP, or the vendor app over the dongle's hotspot (medium) | Sungrow (active) |
| [Super73 connected e-bike](super73-ebike.md) | BLE | Identify-only (untested) | Account login (gates the bike) | Super73 / Comodule |
| [Tapplock ONE / ONE+](tapplock.md) | BLE (Nordic UART, cloud-key) | Identify-only (untested) | Account + cloud claiming; fingerprint local (low) | Tapplock (unsupported) |
| [Tesla vehicle (local BLE)](tesla-vehicle-ble.md) | BLE | Spec Available (untested) | Key enrolment (NFC card / paired phone) | Tesla, Inc. |
| [Therabody Theragun and Recovery Devices](therabody-theragun.md) | BLE (framed commands) | Spec Available (untested) | None needed (low) | Therabody (active) |
| [TP-Link Archer Routers](tplink-archer-routers.md) | WiFi (HTTP, RSA and AES encrypted forms) | Spec Available (untested) | Web page or Tether, then the admin password (medium) | TP-Link (active) |
| [TP-Link Deco Mesh Wi-Fi](tplink-deco.md) | WiFi (HTTPS, RSA and AES encrypted JSON) | Spec Available (untested) | Deco app and TP-Link ID once, then the owner password (medium) | TP-Link (active) |
| [Typhur Sync Gold Meat Thermometer](typhur-sync-gold.md) | 915 MHz radio, BLE | Identify-only (untested) | Vendor app (low) | Typhur (active) |
| [Uplift / Jiecang standing desk](uplift-desk-ble.md) | BLE | Spec Available (untested) | None needed (unauthenticated) | Jiecang (retailed as Uplift Desk) |
| [Upright GO](upright-go.md) | BLE | Spec Available (untested) | No pairing seen | Upright |
| [Urtopia smart e-bike](urtopia-ebike.md) | BLE | Spec Available (untested) | Cloud-assisted binding | New Urtopia |
| [Viatom / Wellue O2Ring Oximeters](viatom-o2ring.md) | BLE (framed requests) | Spec Available (untested) | None needed (low) | Viatom (Shenzhen Viatom Technology) (active) |
| [WD My Cloud NAS](wd-mycloud.md) | LAN (HTTP, XML and JSON) | Spec Available (untested) | Web page, then the administrator password (low) | Western Digital (active) |
| [Worx Landroid Robot Mowers](worx-landroid.md) | Wi-Fi/LAN (HTTP JSON) on 2014-2016 models, BLE on later ones | Spec Available (untested) | Mower PIN (old models) | Worx (Positec) |
| [xBloom Studio / Original Coffee Machine](xbloom-ble.md) | BLE | Spec Available (untested) | None, connect directly (medium) | xBloom (active) |
| [Yamaha MusicCast](yamaha-musiccast.md) | Wi-Fi/Ethernet, HTTP JSON on port 80 and UDP events | Spec Available (untested) | Ethernet, or Wi-Fi with the vendor app or WPS (medium) | Yamaha (active) |
| [Yamaha AV receivers (YNCA)](yamaha-ynca.md) | Ethernet/Wi-Fi TCP 50000 or RS-232, text lines | Spec Available (untested) | Ethernet or RS-232, turn on Network Standby (medium) | Yamaha (active) |
| [YI Home Camera](yi-home-camera.md) | Wi-Fi | Identify-only (untested) | YI Home app | YI Technology |
| [Zeemote JS1](zeemote-js1.md) | Bluetooth Classic (RFCOMM) | Identify-only (untested) | PIN 0000 | Zeemote |
| [Zendure SolarFlow](zendure-solarflow.md) | BLE (JSON) | Spec Available (untested) | None, connect directly (medium) | Zendure (active) |
| [Zeo Sleep Manager Pro](zeo-sleep-manager.md) | Bluetooth Classic (RFCOMM) | Identify-only (untested) | Lift off dock, pair | Zeo |
| [Zhsunyco easyTag E-Paper Tag](zhsunyco-easytag-esl.md) | BLE | Spec Available (untested) | None (low) | Zhsunyco |
| [Zhsunyco WOLINK E-Paper Tag](zhsunyco-wolink-esl.md) | BLE | Spec Available (untested) | None (medium) | Zhsunyco |
| [Eve Matter accessories](eve-matter.md) | Matter (Thread/Wi-Fi) | Identify-only (untested) | Matter commissioning with setup code (medium) | Eve Systems (active) |
| [Futurehome Smarthub](futurehome-smarthub.md) | Local MQTT (FIMP, TCP 1884) | Spec Available (untested) | Enable local broker in app, then LAN MQTT (low) | Futurehome (active) |
| [Homematic IP (CCU/HCU hub)](homematic-ip.md) | WiFi (XML-RPC/JSON-RPC, or HCU WebSocket) | Spec Available (untested) | Teach-in on hub; LAN API, enable auth (medium) | eQ-3 / Homematic IP (active) |
| [Abode Cam 3](abode-cam-3.md) | BLE | Spec Available (untested) | BLE Wi-Fi setup, cloud key | Abode Systems |
| [Abode Lock](abode-lock.md) | BLE | Identify-only (untested) | Abode app | Abode Systems |
| [AiCare iTPMS tyre pressure sensors](aicare-ble-tpms.md) | BLE | Spec Available (untested) | None, broadcasts | AiCare (Shenzhen ElinkThings) |
| [AliveCor KardiaMobile 6L and KardiaMobile Card](alivecor-kardia.md) | BLE | Spec Available (untested) | None, code from the name | AliveCor |
| [Alpicool and Flex car fridges](alpicool-car-fridge.md) | BLE | Spec Available (untested) | `ble_direct` | Alpicool |
| [eero mesh routers](amazon-eero.md) | BLE | Spec Available (untested) | eero app, cloud account | eero (Amazon) |
| [Amazon Halo bands](amazon-halo.md) | BLE | Identify-only (untested) | Not possible, service closed | Amazon |
| [Ambient Weather consoles](ambient-weather-console.md) | Wi-Fi (sends to you) + BLE setup | Spec Available (untested) | Bluetooth or the console web page, no account | Ambient Weather |
| [Anker SOLIX power stations (Bluetooth)](anker-solix-ble.md) | BLE | Spec Available (untested) | None, key exchange on connect | Anker |
| [Anker SOLIX home energy (Modbus)](anker-solix-modbus.md) | Wi-Fi / Ethernet, Modbus TCP | Spec Available (untested) | Anker app once, then none | Anker |
| [Anycubic Kobra printers (LAN mode)](anycubic-kobra-lan.md) | Wi-Fi, MQTT over TLS | Spec Available (untested) | LAN mode on the printer screen | Anycubic |
| [A. O. Smith iCOMM water heaters](aosmith-icomm.md) | BLE | Spec Available (untested) | Bluetooth button, PIN from the name | A. O. Smith |
| [Apera ZenTest pocket testers](apera-zentest.md) | BLE | Spec Available (untested) | BLE, long press to enable | Apera Instruments |
| [Audio Pro multiroom speakers](audio-pro-linkplay.md) | Wi-Fi, HTTP | Spec Available (untested) | Wi-Fi Connect button, no account | Audio Pro |
| [Aventon e-bikes](aventon-ebike.md) | BLE | Identify-only (untested) | Aventon app | Aventon |
| [Basis Peak](basis-peak.md) | BLE | Spec Available (untested) | Pair, then set the clock | Basis Science (Intel) |
| [Beats headphones and speakers](beats-headphones.md) | BLE + Bluetooth Classic (SPP) | Spec Available (untested) | Normal headphone pairing | Beats (Apple) |
| [BedJet 3 and V2](bedjet.md) | BLE | Spec Available (untested) | BLE, no pairing | BedJet |
| [Beha Bluetooth panel heaters](beha-ble-heater.md) | BLE | Spec Available (untested) | BLE pairing, 3 s button hold | Beha |
| [Bestway Lay-Z-Spa and SaluSpa hot tubs](bestway-layz-spa.md) | Wi-Fi, TCP 12416 and UDP 12414 | Spec Available (untested) | Wi-Fi button, then passcode | Bestway |
| [Birdfy bird feeder cameras](birdfy-feeder.md) | BLE | Spec Available (untested) | Wi-Fi details over Bluetooth, account | Netvue |
| [Blackstar BEAM amplifiers](blackstar-beam.md) | BLE | Identify-only (untested) | BLE pairing | Blackstar Amplification |
| [Blink cameras and Sync Modules](blink-camera.md) | Wi-Fi (setup only) | Identify-only (untested) | Blink app, cloud account | Blink (Amazon) |
| [Bluesound and BluOS players](bluesound-bluos.md) | Wi-Fi / Ethernet, HTTP | Spec Available (untested) | BluOS app or Ethernet, then none | Bluesound (Lenbrook) |
| [BMW Motorrad ConnectedRide cradle and heated jacket](bmw-motorrad-connectedride.md) | BLE | Identify-only (untested) | `cloud_account` | BMW Motorrad |
| [Bold Smart Cylinder](bold-smart-lock.md) | BLE | Identify-only (untested) | `cloud_account` | Bold Security Technology |
| [Bond Bridge and Smart by Bond devices](bond-bridge.md) | Wi-Fi/LAN | Spec Available (untested) | `cloud_account` | Olibra |
| [Bosch Levelling Remote lasers](bosch-leveling-lasers.md) | BLE | Spec Available (untested) | `ble_direct` | Bosch Power Tools |
| [Bose headphones and SoundLink speakers](bose-bmap-headphones.md) | Bluetooth Classic | Spec Available (untested) | `bt_classic_pairing` | Bose |
| [BOSS Katana Gen 3 amplifier](boss-katana-gen3.md) | BLE | Spec Available (untested) | `ble_direct` | BOSS (Roland) |
| [Bowers & Wilkins headphones](bowers-wilkins-headphones.md) | BLE | Identify-only (untested) | `ble_direct` | Bowers & Wilkins |
| [BR and KY Bluetooth tyre pressure sensors](br-ky-ble-tpms.md) | BLE | Spec Available (untested) | None, broadcasts | Unknown (sold as Pecham, Bekubee and others) |
| [Bryton Gardia R300L radar](bryton-gardia-radar.md) | BLE | Spec Available (untested) | `ble_direct` | Bryton |
| [Canon EOS and PowerShot cameras (Bluetooth)](canon-eos-ble.md) | BLE | Spec Available (untested) | `ble_direct` | Canon |
| [Cardo Packtalk and Freecom intercoms](cardo-intercom.md) | BLE | Spec Available (untested) | `ble_direct` | Cardo Systems |
| [Catlink litter boxes, feeders and fountains](catlink-pet-devices.md) | BLE | Identify-only (untested) | `cloud_account` | Catlink |
| [Celestron Origin observatory](celestron-origin.md) | Wi-Fi/LAN | Spec Available (untested) | `none` | Celestron |
| [ChargePoint Home Flex charger](chargepoint-home-flex.md) | BLE | Identify-only (untested) | `ble_provisioning` | ChargePoint |
| [Chatillon DF II force gauge](chatillon-dfii-force-gauge.md) | Serial | Spec Available (untested) | `wired` | AMETEK Chatillon |
| [Circular Ring](circular-ring.md) | BLE | Identify-only (untested) | `cloud_account` | Circular SAS |
| [Control4 controllers (Director)](control4-director.md) | Wi-Fi/LAN | Spec Available (untested) | `cloud_account` | Snap One |
| [CORE body temperature sensor](core-body-temperature-sensor.md) | BLE | Spec Available (untested) | `ble_direct` | greenTEG |
| [Cosmo Connected helmet and bike lights](cosmo-connected-lights.md) | BLE | Spec Available (untested) | `ble_direct` | Cosmo Connected |
| [Cowboy electric bike](cowboy-ebike.md) | BLE | Spec Available (untested) | `ble_direct` | Cowboy |
| [Creality Wi-Fi Box and cloud printers](creality-wifi-box.md) | Wi-Fi/LAN | Identify-only (untested) | `softap_http` | Creality |
| [Cricut cutters and heat presses (Bluetooth)](cricut-bluetooth-cutters.md) | BLE | Identify-only (untested) | `cloud_account` | Cricut |
| [Deeper castable sonar](deeper-sonar.md) | Wi-Fi/LAN | Identify-only (untested) | `none` | Deeper |
| [Delta Dore Tydom gateway](deltadore-tydom.md) | Wi-Fi/LAN | Spec Available (untested) | `cloud_account` | Delta Dore |
| [Denon and Marantz HEOS players](denon-heos.md) | Wi-Fi/LAN | Spec Available (untested) | `cloud_account` | Denon / Marantz (Sound United) |
| [DJI drones (Bluetooth)](dji-drones-ble.md) | BLE | Identify-only (untested) | `cloud_account` | DJI |
| [D-Link DCS-930L and DCS-935L cameras](dlink-dcs-cameras.md) | Wi-Fi/LAN | Identify-only (untested) | `device_ui` | D-Link |
| [D-Link mydlink Home plug, sensors and hub](dlink-mydlink-home.md) | Wi-Fi/LAN | Spec Available (untested) | WPS, PIN for control (medium) | D-Link (unsupported) |
| [Dometic CFX3 coolers](dometic-cfx3-cooler.md) | Wi-Fi/LAN | Spec Available (untested) | On the cooler (medium) | Dometic (active) |
| [Domyos bikes and ellipticals](domyos-bikes-ellipticals.md) | BLE | Spec Available (untested) | None needed (medium) | Domyos (Decathlon) (active) |
| [dormakaba Bluetooth lock](dormakaba-bluetooth-lock.md) | BLE | Identify-only (untested) | Vendor app (low) | dormakaba (active) |
| [Dreame and MOVA robots](dreame-mova-robots.md) | Wi-Fi/LAN | Identify-only (untested) | Vendor app (low) | Dreame (active) |
| [Dremel DigiLab 3D printers](dremel-digilab-3d-printers.md) | Wi-Fi/LAN | Spec Available (untested) | On the printer (medium) | Dremel (active) |
| [Dreo Wi-Fi setup](dreo-wifi-setup.md) | BLE | Spec Available (untested) | Vendor app (low) | Dreo (active) |
| [ecobee setup over Bluetooth](ecobee-ble-setup.md) | BLE | Spec Available (untested) | Vendor app (low) | ecobee (active) |
| [Ecovacs Deebot setup](ecovacs-deebot-setup.md) | Wi-Fi/LAN | Spec Available (untested) | Robot's own Wi-Fi (low) | Ecovacs (active) |
| [EcoWater and Ayla Wi-Fi setup](ecowater-ayla-wifi-setup.md) | BLE | Spec Available (untested) | Over Bluetooth (medium) | EcoWater Systems (active) |
| [Edifier headphones and speakers](edifier-connect-audio.md) | BLE | Spec Available (untested) | None needed (low) | Edifier (active) |
| [Edimax IC-3115W camera](edimax-ic-3115w-camera.md) | Wi-Fi/LAN | Spec Available (untested) | Cable or WPS (medium) | Edimax (active) |
| [Edimax SP-1101W and SP-2101W smart plugs](edimax-smart-plug.md) | Wi-Fi/LAN | Spec Available (untested) | Vendor app (medium) | Edimax (active) |
| [ednet cube move camera (87240)](ednet-cube-move-camera.md) | Wi-Fi/LAN | Identify-only (untested) | Vendor app (low) | ednet (unsupported) |
| [ednet.power gateway (84290)](ednet-power-gateway.md) | Wi-Fi/LAN | Identify-only (untested) | Vendor app (low) | ednet (unsupported) |
| [Eight Sleep Pod](eight-sleep-pod.md) | BLE | Spec Available (untested) | Vendor app (medium) | Eight Sleep (active) |
| [Elite smart trainers](elite-smart-trainers.md) | BLE | Spec Available (untested) | None needed (low) | Elite (active) |
| [Elvie Pump](elvie-pump.md) | BLE | Spec Available (untested) | None needed (low) | Chiaro Technology (Elvie) (active) |
| [eQ-3 eqiva Bluetooth Smart Lock](eqiva-bluetooth-smart-lock.md) | BLE | Spec Available (untested) | None needed (medium) | eQ-3 (active) |
| [Eufy Clean robot vacuums](eufy-clean-robots.md) | BLE | Spec Available (untested) | Vendor app (low) | Anker (eufy) (active) |
| [Evolve electric skateboards](evolve-skateboards.md) | BLE | Identify-only (untested) | None needed (low) | Evolve Skateboards (active) |
| [Ezlo hubs](ezlo-hub.md) | LAN (HTTPS) | Identify-only (untested) | `cloud_account` (medium) | Ezlo Innovation |
| [FABA+ story player](faba-story-player.md) | BLE | Identify-only (untested) | Vendor app (low) | Maikii (FABA) (active) |
| [FanLamp Pro and LampSmart Pro ceiling lights](fanlamp-ble-adv.md) | BLE adverts sent by the client | Spec Available (untested) | Power-cycle, then pair by advert | Various (Jingyuan apps) |
| [Fender Mustang GT, GTX and Rumble amplifiers](fender-mustang-gt-amps.md) | BLE | Spec Available (untested) | None needed (low) | Fender (active) |
| [FireBoard thermometers](fireboard-thermometers.md) | BLE | Spec Available (untested) | None needed (medium) | FireBoard Labs (active) |
| [Firewalla setup over Bluetooth](firewalla-ble-setup.md) | BLE | Spec Available (untested) | Vendor app (low) | Firewalla (active) |
| [FIXD car sensor](fixd-car-sensor.md) | BLE | Spec Available (untested) | None needed (low) | FIXD (active) |
| [FlashForge 3D printers](flashforge-3d-printers.md) | Wi-Fi/LAN | Spec Available (untested) | On the printer (medium) | FlashForge (active) |
| [Flipr pool analyser](flipr-pool-analyser.md) | BLE | Spec Available (untested) | Over Bluetooth (low) | CTAC-Tech (Flipr) (active) |
| [Fluval lights (FluvalConnect app)](fluval-connect-lights.md) | BLE | Spec Available (untested) | None needed (medium) | Fluval (Hagen) (active) |
| [Fluval lights (FluvalSmart app)](fluval-smart-lights.md) | BLE | Spec Available (untested) | None needed (medium) | Fluval (Hagen) (active) |
| [FOBO tire pressure sensors](fobo-tire-pressure-sensors.md) | BLE | Spec Available (untested) | None needed (low) | Salutica (FOBO) (active) |
| [Foresight Mach 2 speed radar](foresight-mach-2-radar.md) | BLE | Spec Available (untested) | None needed (low) | Foresight Sports (active) |
| [Fujifilm X and GFX cameras](fujifilm-x-gfx-cameras.md) | BLE | Spec Available (untested) | Camera menu (medium) | Fujifilm (active) |
| [Galcon GL6100BT](galcon-gl6100bt.md) | BLE | Spec Available (untested) | None needed (medium) | Galcon (active) |
| [GARDENA smart Gateway](gardena-smart-gateway.md) | Wi-Fi/LAN | Spec Available (untested) | Vendor app, then label password (medium) | GARDENA (Husqvarna) (active) |
| [GE Appliances service port (GEA)](ge-appliances-gea-serial.md) | UART | Spec Available (untested) | Serial adapter (medium) | GE Appliances (active) |
| [Generac Mobile Link Generators](generac-mobile-link.md) | Wi-Fi setup, cloud | Identify-only (untested) | Vendor app | Generac |
| [Genie Aladdin Connect](genie-aladdin-connect.md) | BLE setup, cloud | Identify-only (untested) | Vendor app | Genie |
| [Giant and Liv e-bikes (RideControl)](giant-ridecontrol.md) | BLE | Spec Available (untested) | BLE direct | Giant |
| [Gigaset Elements Base and Cameras](gigaset-elements.md) | HTTPS server, BLE setup | Identify-only (untested) | Local server | Gigaset |
| [GL.iNet Routers](glinet-routers.md) | LAN HTTP | Spec Available (untested) | Admin password | GL.iNet |
| [GloryFit Watches](gloryfit-band.md) | BLE | Spec Available (untested) | `ble_direct` (low) | Various (GloryFit app) |
| [GoPro HERO and MAX Cameras](gopro-camera.md) | BLE, Wi-Fi HTTP | Spec Available (untested) | BLE pairing | GoPro |
| [Growatt Inverters](growatt-inverter.md) | Modbus TCP, BLE | Spec Available (untested) | Stick setup | Growatt |
| [Happiest Baby SNOO and Scale](happiest-baby-snoo.md) | BLE, Wi-Fi setup | Spec Available (untested) | BLE direct | Happiest Baby |
| [Harvia Xenio WiFi Sauna Control](harvia-xenio-wifi.md) | Wi-Fi setup, cloud | Spec Available (untested) | Panel hotspot | Harvia |
| [Hayward Pool Heat Pumps with EyesPool](hayward-eyespool.md) | BLE, cloud | Spec Available (untested) | Vendor app | Hayward |
| [Hive Heating Receivers and Sensors](hive-home.md) | Zigbee | Identify-only (untested) | Zigbee join | Hive |
| [HOBOT Window Cleaning Robots](hobot-window-robot.md) | BLE | Spec Available (untested) | BLE direct | HOBOT |
| [Hohem iSteady Gimbals](hohem-gimbal.md) | BLE | Spec Available (untested) | BLE direct | Hohem |
| [Hollyland Mars and Pyro Wireless Video](hollyland-wireless-video.md) | Wi-Fi, UDP, RTSP | Spec Available (untested) | Unit Wi-Fi | Hollyland |
| [Holy Stone Camera Drones](holystone-drone.md) | Wi-Fi, RTSP | Spec Available (untested) | Drone Wi-Fi | Holy Stone |
| [Honeywell Home and Resideo Thermostats](honeywell-resideo-thermostat.md) | BLE setup, cloud | Identify-only (untested) | Vendor app | Resideo |
| [Hotone Ampero Control](hotone-ampero-control.md) | BLE, BLE MIDI | Spec Available (untested) | BLE direct | Hotone |
| [HP Sprocket Photo Printers](hp-sprocket.md) | Bluetooth Classic, BLE | Spec Available (untested) | Bluetooth pairing | HP |
| [HPE Networking Instant On](hpe-instant-on.md) | BLE name, LAN HTTP | Spec Available (untested) | Vendor app | HPE |
| [Huawei HiLink Routers](huawei-hilink-router.md) | LAN HTTP | Spec Available (untested) | Admin password | Huawei |
| [Motorola and Hubble Baby Monitors](hubble-motorola-monitor.md) | LAN HTTP, RTSP | Spec Available (untested) | Camera hotspot | Binatone |
| [Hubitat Elevation Hub](hubitat-hub.md) | LAN HTTP | Spec Available (untested) | Hub web page | Hubitat |
| [Humane Ai Pin with PenumbraOS](humane-ai-pin.md) | LAN HTTP | Spec Available (untested) | USB install | Humane |
| [Hunter Douglas PowerView Hub and Gateway](hunter-douglas-powerview-hub.md) | LAN HTTP | Spec Available (untested) | None | Hunter Douglas |
| [Hunter Douglas PowerView Gen 3 Shades](hunter-douglas-powerview.md) | BLE | Spec Available (untested) | BLE direct | Hunter Douglas |
| [Tuiss SmartView and Bliss Blinds](hunter-douglas-tuiss.md) | BLE | Spec Available (untested) | BLE direct | Hunter Douglas Europe |
| [Husqvarna Automower](husqvarna-automower.md) | BLE | Spec Available (untested) | BLE pairing and PIN | Husqvarna |
| [HUUM UKU WiFi Sauna Controller](huum-sauna.md) | TCP to a server | Identify-only (untested) | Local server | HUUM |
| [iConsole+ Fitness Machines](iconsole-fitness-equipment.md) | BLE | Spec Available (untested) | BLE direct | Changyow |
| [igloohome Smart Locks](igloohome-smart-lock.md) | BLE | Identify-only (untested) | Vendor app | igloohome |
| [haveltec ILOCKIT](ilockit-bike-lock.md) | BLE | Spec Available (untested) | BLE pairing | haveltec |
| [INNOVV Motorcycle Dashcams](innovv-dashcam.md) | Wi-Fi HTTP, RTSP | Spec Available (untested) | Camera Wi-Fi | INNOVV |
| [instax Link printers](instax-link.md) | BLE | Spec Available (untested) | None (BLE direct) | Fujifilm |
| [ISEO Argo locks](iseo-argo-ble.md) | BLE | Spec Available (untested) | Enrol with the Master Card | ISEO Serrature |
| [iSmartGate](ismartgate.md) | Wi-Fi (HTTP) | Spec Available (untested) | Maker's app, then name and password | Remsol (iSmartGate) |
| [Jabra Elite 10](jabra-elite-10.md) | Bluetooth Classic | Spec Available (untested) | Bluetooth pairing | Jabra (GN Audio) |
| [Jackery Explorer](jackery-power-station.md) | BLE | Spec Available (untested) | Key from the Jackery account | Jackery |
| [Jacuzzi SmartTub](jacuzzi-smarttub.md) | BLE (Wi-Fi setup) | Spec Available (untested) | BLE provisioning, cloud account | Jacuzzi Group |
| [Jawbone UP](jawbone-up.md) | BLE | Spec Available (untested) | Pair by tapping the band | Jawbone (Aliph) |
| [JBL headphones](jbl-headphones.md) | BLE | Spec Available (untested) | No pairing for control, as far as we know | Harman (JBL) |
| [JBL PartyBox](jbl-partybox.md) | BLE | Spec Available (untested) | No pairing for control, as far as we know | Harman (JBL) |
| [Jooki](jooki-speaker.md) | MQTT over WebSocket, HTTP | Spec Available (untested) | Wi-Fi setup in the app | MuuseLabs |
| [Kärcher Smart Control](karcher-smart-control-washers.md) | BLE | Spec Available (untested) | None (BLE direct) | Alfred Kärcher SE & Co. KG |
| [KEF LS50 Wireless / LSX](kef-ls50-wireless-lsx.md) | Wi-Fi (TCP 50001) | Spec Available (untested) | Join the speaker's Wi-Fi, then yours | KEF |
| [Keurig Remote Brew](keurig-remote-brew.md) | BLE | Spec Available (untested) | QR code on the machine, then BLE | Keurig Dr Pepper |
| [Kosmos Smart Machines](kosmos-robotics.md) | BLE | Spec Available (untested) | None (BLE direct) | Thames & Kosmos / KOSMOS |
| [Kwikset Halo / Aura](kwikset-halo-aura.md) | BLE | Spec Available (untested) | Vendor app (account), Matter on some models | Kwikset |
| [La Marzocco espresso machines](la-marzocco-espresso.md) | BLE | Spec Available (untested) | Token, read in pairing mode | La Marzocco |
| [LaserPecker engravers](laserpecker-engravers.md) | BLE | Spec Available (untested) | None (BLE direct) | LaserPecker (Shenzhen Hingin Technology) |
| [Lattis Ellipse](lattis-ellipse.md) | BLE | Spec Available (untested) | Needs old app data (servers decide) | Lattis (formerly Velo Labs) |
| [Ledlenser Connect](ledlenser-connect.md) | BLE | Spec Available (untested) | None (BLE direct) | Ledlenser |
| [Leggett & Platt beds](leggett-platt-bed.md) | BLE | Spec Available (untested) | Power cycle, then pair in the app | Leggett & Platt |
| [LEGO Powered Up](lego-powered-up.md) | BLE | Spec Available (untested) | None (BLE direct) | LEGO |
| [Level Lock](level-lock.md) | BLE | Spec Available (untested) | Vendor app or Apple Home | Level Home |
| [LevelMatePRO](levelmatepro-rv.md) | BLE | Spec Available (untested) | None (BLE direct) | LogicBlue Technology |
| [Leviton Decora Smart Wi-Fi](leviton-decora-smart-wifi.md) | HomeKit over Wi-Fi | Spec Available (untested) | My Leviton app or Apple Home | Leviton |
| [LifeSpan treadmills and bikes](lifespan-fitness-equipment.md) | BLE | Spec Available (untested) | None (BLE direct) | LifeSpan Fitness |
| [LightMode helmet kit](lightmode-helmet.md) | BLE | Spec Available (untested) | Button pairing mode (BLE) | LightMode |
| [LINAK beds](linak-bed-control.md) | BLE | Spec Available (untested) | Pairing within 3 minutes of power-on | LINAK |
| [LINKA bike locks](linka-bike-lock.md) | BLE | Spec Available (untested) | Maker's account gives the key | LINKA (Velasso) |
| [LIVALL helmets](livall-helmet.md) | BLE / Bluetooth audio | Spec Available (untested) | None (BLE direct) | LIVALL |
| [Living.AI AIBI](living-ai-aibi.md) | BLE | Spec Available (untested) | BLE provisioning | Living.AI |
| [Lockly](lockly-smart-lock.md) | BLE | Spec Available (untested) | Vendor app (account) | Lockly |
| [Logi Circle cameras](logitech-circle.md) | BLE (setup) / HomeKit | Spec Available (untested) | Bluetooth provisioning | Logitech |
| [LOQED smart lock](loqed-smart-lock.md) | Wi-Fi (HTTP) / BLE | Spec Available (untested) | Maker's app; keys from its web page | LOQED (Shelly) |
| [Love Spouse and MuSE Toys](love-spouse-toys.md) | BLE | Spec Available (untested) | BLE, no pairing | Various (Love Spouse app) |
| [Lovense Toys](lovense-toys.md) | BLE | Spec Available (untested) | BLE, no pairing | Lovense |
| [Lumos Bike Helmets and Remote](lumos-helmet.md) | BLE | Identify-only (untested) | BLE, no pairing | Lumos |
| [Lunii FLAM](lunii-flam.md) | Wi-Fi | Identify-only (untested) | Maker's app | Lunii |
| [Lutron RadioRA 2 Main Repeater](lutron-radiora2.md) | LAN | Spec Available (untested) | Network cable and installer software | Lutron |
| [V380 Wi-Fi Cameras](macrovideo-v380-camera.md) | BLE | Spec Available (untested) | BLE, Wi-Fi details | Macro-video (V380) |
| [Magicshine Bike Lights (older Bluetooth models)](magicshine-legacy-lights.md) | BLE | Spec Available (untested) | BLE, no pairing | Magicshine |
| [Magicshine SeeMee Radar Tail Lights](magicshine-seemee.md) | BLE | Spec Available (untested) | BLE, no pairing | Magicshine |
| [Magicshine Velo Link Bike Lights](magicshine-velo-link.md) | BLE | Spec Available (untested) | BLE, no pairing | Magicshine |
| [Mahle ebikemotion X35 and X20 E-bike Drives](mahle-ebikemotion.md) | BLE | Spec Available (untested) | BLE, no pairing | Mahle (ebikemotion) |
| [Makeblock mBot and Bluetooth Module](makeblock-mbot.md) | BLE | Identify-only (untested) | BLE, no pairing | Makeblock |
| [Mammotion Luba and Yuka Robot Mowers](mammotion-luba.md) | BLE | Spec Available (untested) | BLE, no pairing | Mammotion |
| [Masterbuilt Bluetooth Smokers](masterbuilt-smoker.md) | BLE | Spec Available (untested) | See page | Masterbuilt |
| [Master Lock Bluetooth Locks](masterlock-vault.md) | BLE | Identify-only (untested) | See page | Master Lock |
| [Maytronics Dolphin Pool Robots (first MyDolphin app)](maytronics-dolphin-legacy.md) | BLE | Spec Available (untested) | BLE, no pairing | Maytronics |
| [Maytronics Dolphin Pool Robots (MyDolphin Plus)](maytronics-dolphin-plus.md) | BLE | Spec Available (untested) | BLE, no pairing | Maytronics |
| [The MeatStick Wireless Thermometers](meatstick-thermometer.md) | BLE | Spec Available (untested) | BLE, no pairing | The MeatStick |
| [Melitta Barista T and TS Smart Coffee Machines](melitta-barista-smart.md) | BLE | Spec Available (untested) | See page | Melitta |
| [Mertik Maxitrol Wi-Fi Fireplace Modules](mertik-maxitrol-fireplace.md) | Wi-Fi | Spec Available (untested) | Vendor app, then LAN | Mertik Maxitrol |
| [Mevo Live Streaming Cameras](mevo-live-cameras.md) | BLE | Identify-only (untested) | BLE, no pairing | Mevo (Logitech) |
| [Micro-Air EasyTouch RV Thermostats](microair-easytouch.md) | BLE | Spec Available (untested) | BLE, no pairing | Micro-Air |
| [MicroBot Push](microbot-push.md) | BLE | Spec Available (untested) | See page | Naran (Prota) |
| [Miele@home Appliances](miele-home.md) | Wi-Fi | Spec Available (untested) | Own Wi-Fi network, no cloud | Miele |
| [Miku Pro Baby Monitor](miku-baby-monitor.md) | BLE | Identify-only (untested) | BLE, then cloud | Miku |
| [Minn Kota i-Pilot Link Trolling Motors](minn-kota-ipilot.md) | Bluetooth Classic | Identify-only (untested) | Pair in phone settings | Minn Kota (Johnson Outdoors) |
| [Misfit Shine, Flash, Ray and Phase](misfit-wearables.md) | BLE | Spec Available (untested) | BLE, no pairing | Misfit (Fossil) |
| [Misty II Robot](misty-robotics-misty-ii.md) | Wi-Fi | Spec Available (untested) | Maker's app | Misty Robotics |
| [Mitsubishi MA Touch Thermostat (PAR-CT01MAU)](mitsubishi-ma-touch-ble.md) | BLE | Spec Available (untested) | BLE, no pairing | Mitsubishi Electric |
| [Mobvoi TicWatch Pairing Service](mobvoi-ticwatch.md) | BLE | Identify-only (untested) | BLE, no pairing | Mobvoi |
| [Moen Flo and Smart Water Devices (Bluetooth setup)](moen-flo.md) | BLE | Identify-only (untested) | BLE, then cloud | Moen |
| [Molekule Air Purifiers](molekule-air.md) | BLE | Identify-only (untested) | BLE, then cloud | Molekule |
| [Motorline Gate Controllers](motorline-gate.md) | BLE | Identify-only (untested) | Maker's app | Motorline |
| [myQ Garage Hubs and Openers (Bluetooth)](myq-chamberlain.md) | BLE | Identify-only (untested) | Maker's app | Chamberlain |
| [Mysa Smart Thermostats (Bluetooth setup)](mysa-thermostat.md) | BLE | Identify-only (untested) | BLE, then cloud | Mysa |
| [MySmartBlinds Blind Motors](mysmartblinds.md) | BLE | Spec Available (untested) | BLE, no pairing | MySmartBlinds |
| [Nanit Baby Cameras](nanit-camera.md) | Wi-Fi | Identify-only (untested) | Vendor app and account | Nanit |
| [Nanoleaf Panels, Lines and Wi-Fi Essentials](nanoleaf.md) | Wi-Fi | Spec Available (untested) | Hold the button for a token | Nanoleaf |
| [Napoleon eFIRE Fireplaces](napoleon-efire.md) | BLE | Spec Available (untested) | BLE, no pairing | Napoleon |
| [Narwal Flow and Freo Robot Vacuums](narwal-robot.md) | Wi-Fi | Spec Available (untested) | Vendor app, then LAN | Narwal |
| [Anker Nebula Projectors](nebula-projectors.md) | BLE | Identify-only (untested) | BLE, no pairing | Anker |
| [Nello One Door Opener](nello-one.md) | Wi-Fi | Identify-only (untested) | Light flashes | Nello (Locumi Labs) |
| [Neo Smart Blinds Blue](neo-smart-blinds-blue.md) | BLE | Spec Available (untested) | None (BLE direct) | Neo Smart Blinds |
| [Neo Smart Controller](neo-smart-blinds-controller.md) | WiFi | Spec Available (untested) | App setup, then local HTTP | Neo Smart Blinds |
| [Nespresso Smart Machines](nespresso-smart.md) | BLE | Spec Available (untested) | None (BLE direct) | Nespresso |
| [Netatmo (HomeKit devices)](netatmo-homekit-devices.md) | BLE + WiFi (HomeKit) | Identify-only (untested) | App or HomeKit | Netatmo |
| [Nextbase Dash Cams](nextbase-dashcam.md) | WiFi + BLE | Identify-only (untested) | Join camera Wi-Fi | Nextbase |
| [Nice IT4WIFI](nice-it4wifi.md) | WiFi | Spec Available (untested) | App setup, then local TLS | Nice S.p.A. |
| [Nike Adapt](nike-adapt.md) | BLE | Spec Available (untested) | System reset, then key exchange | Nike |
| [Nikon SnapBridge Cameras](nikon-snapbridge-cameras.md) | BLE | Spec Available (untested) | Pair in the camera menu | Nikon |
| [Ninja Woodfire Grill](ninja-woodfire-grill.md) | BLE | Identify-only (untested) | None (BLE direct) | SharkNinja |
| [Norman ShadeAuto Hub](norman-shadeauto-hub.md) | WiFi | Spec Available (untested) | App setup, then local HTTP | Norman (Nien Made) |
| [NUX Mighty Amps](nux-mighty-amps.md) | BLE | Spec Available (untested) | None (BLE direct) | NUX (Cherub Technology) |
| [OASE FM-Master EGC](oase-fm-master-egc.md) | WiFi | Spec Available (untested) | App setup, then local UDP and TLS | OASE |
| [OKIN / DewertOkin Beds](okin-smart-bed.md) | BLE | Spec Available (untested) | None (BLE direct) | DewertOkin |
| [Onkyo and Integra Receivers](onkyo-eiscp-receivers.md) | LAN | Spec Available (untested) | Receiver network menu | Onkyo |
| [OpenIPC Cameras](openipc-cameras.md) | WiFi | Spec Available (untested) | Flash, then set a password | OpenIPC |
| [OSIM Massagers](osim-massage-devices.md) | WiFi | Identify-only (untested) | OSIM app | OSIM |
| [Owl Labs Meeting Owl](owl-labs-meeting-owl.md) | BLE | Identify-only (untested) | USB, or vendor app for Wi-Fi | Owl Labs |
| [Panasonic Comfort Cloud Adaptor](panasonic-comfort-cloud-adapter.md) | BLE | Identify-only (untested) | Comfort Cloud app | Panasonic |
| [Panasonic LUMIX Cameras](panasonic-lumix-cameras.md) | WiFi + BLE | Spec Available (untested) | Camera menu, join camera Wi-Fi | Panasonic |
| [Pentair / Erie Water Softener](pentair-erie-softener.md) | WiFi | Spec Available (untested) | App or local setup network | Pentair (Erie Water Treatment) |
| [Perfect Company Scales](perfect-company-scales.md) | BLE | Spec Available (untested) | None (BLE direct) | Perfect Company |
| [Petcube Cameras](petcube-cameras.md) | BLE | Identify-only (untested) | Petcube app | Petcube |
| [PETLIBRO Lite Feeders](petlibro-lite-feeders.md) | WiFi | Identify-only (untested) | App once for the local key | PETLIBRO |
| [Petnet SmartFeeder 2](petnet-smartfeeder-v2.md) | BLE | Spec Available (untested) | Wi-Fi over Bluetooth (server is gone) | Petnet |
| [Petoi Bittle and Nybble](petoi-bittle.md) | BLE + WiFi | Spec Available (untested) | None (BLE direct) | Petoi |
| [Philips SmartSleep Headband](philips-smartsleep-headband.md) | BLE | Identify-only (untested) | None (BLE direct) | Philips |
| [PIN Genie Smart Locks](pin-genie-smart-lock.md) | BLE | Identify-only (untested) | None (BLE direct) | PIN Genie |
| [Plejd Mesh](plejd-mesh.md) | BLE | Spec Available (untested) | Plejd app once for the key | Plejd |
| [Plume Labs Flow](plume-labs-flow.md) | BLE | Spec Available (untested) | None (BLE direct) | Plume Labs |
| [Polar Heart Rate Sensors](polar-heart-rate-sensors.md) | BLE | Spec Available (untested) | None (BLE direct) | Polar |
| [Polaroid Hi-Print 2x3](polaroid-hi-print-gen2.md) | Bluetooth Classic | Spec Available (untested) | Pair in system settings | Polaroid |
| [Positive Grid Spark](positive-grid-spark.md) | BLE | Spec Available (untested) | None (BLE direct) | Positive Grid |
| [Potensic Drone Cameras](potensic-atom-drones.md) | WiFi | Spec Available (untested) | Join drone Wi-Fi | Potensic |
| [QiCYCLE Electric Bikes](qicycle-electric-bikes.md) | BLE | Spec Available (untested) | None (BLE direct) | iRiding |
| [Qolsys IQ Panel](qolsys-iq-panel.md) | LAN (TLS) | Spec Available (untested) | Installer menu, copy a token | Qolsys |
| [REDARC RedVision TVMS](redarc-redvision.md) | BLE | Spec Available (untested) | Bond with passkey; keep-awake + filters | REDARC Electronics |
| [Revolv smart home hub](revolv.md) | LAN | Identify-only (untested) | N/A (cloud shut down) | Revolv (Nest/Google) |
| [Rheem EcoNet](rheem-econet.md) | Wi-Fi | Identify-only (untested) | BLE onboarding; local-mode HTTP | Rheem |
| [Richmat HJ adjustable bed](richmat-bed.md) | BLE | Spec Available (untested) | None; connects without pairing | Qingdao Richmat |
| [Ricoh Theta](ricoh-theta.md) | BLE | Identify-only (untested) | Pair in app; Wi-Fi OSC API | Ricoh |
| [RingConn smart ring](ringconn-ring.md) | BLE | Identify-only (untested) | App pairing | RingConn |
| [Rollease Acmeda Automate (ARC motors)](rollease-acmeda-automate.md) | BLE | Spec Available (untested) | Bind (ECDH); per-device key | Rollease Acmeda |
| [Sengled Zigbee gateway (E39-G8C)](sengled-g4.md) | LAN | Identify-only (untested) | Community firmware flash | Sengled |
| [Sengled Pulse speaker bulb](sengled-pulse.md) | Bluetooth Classic | Spec Available (untested) | Classic-BT pairing | Sengled |
| [Sense home energy monitor](sense-energy-monitor.md) | BLE | Identify-only (untested) | BLE setup; setup-AP HTTP | Sense Labs |
| [Shark robot vacuum](sharkclean-robot.md) | BLE | Identify-only (untested) | BLE Wi-Fi setup | SharkNinja |
| [Shimano E-Tube (Di2 / STEPS)](shimano-etube.md) | BLE | Identify-only (untested) | App pairing | Shimano |
| [Silvercrest SSG500A1 wearable](silvercrest-ssg500a1.md) | BLE | Identify-only (untested) | App pairing | Silvercrest (Lidl) |
| [Solarman inverter loggers](solarman-logger.md) | Wi-Fi/LAN (TCP) and BLE | Spec Available (untested) | `softap_http` | Solarman (IGEN Tech) (active) |
| [Sole fitness machines](sole-fitness-equipment.md) | BLE | Spec Available (untested) | `ble_direct` | Sole Fitness (Dyaco) (active) |
| [Solem Bluetooth irrigation](solem-bluetooth-watering.md) | BLE | Spec Available (untested) | `ble_direct` | Solem (active) |
| [Sony Alpha and Cyber-shot cameras](sony-alpha-camera.md) | Wi-Fi/LAN and BLE | Spec Available (untested) | `softap_http` | Sony (active) |
| [Sony LED bulb speaker LSPX-102E26](sony-lspx-102e26.md) | Bluetooth Classic | Identify-only (untested) | `bt_classic_pairing` | Sony (unsupported) |
| [Soundbrenner metronomes](soundbrenner-pulse.md) | BLE | Spec Available (untested) | `ble_direct` | Soundbrenner (active) |
| [SpaNET SmartLINK V3 spa](spanet-spa.md) | Wi-Fi/LAN (MQTT) | Spec Available (untested) | `ble_provisioning` | SpaNET (active) |
| [Sub-Zero, Wolf and Cove appliances](subzero-wolf-cove-ble.md) | BLE | Spec Available (untested) | `ble_direct` | Sub-Zero Group (active) |
| [SunPower PVS5 / PVS6](sunpower-pvs.md) | Wi-Fi/LAN | Spec Available (untested) | `none` | SunPower (now run by SunStrong) (shutdown) |
| [Sysgration Bluetooth tyre pressure sensors](sysgration-ble-tpms.md) | BLE | Spec Available (untested) | None, broadcasts | Sysgration |
| [Tablo DVR (legacy)](tablo-dvr.md) | Wi-Fi/LAN | Spec Available (untested) | `none` | Nuvyyo (active) |
| [Tacx smart trainers](tacx-smart-trainers.md) | BLE | Spec Available (untested) | `ble_direct` | Garmin (Tacx) (active) |
| [Technics EAH earbuds and headphones](technics-audio.md) | Bluetooth Classic and BLE | Identify-only (untested) | `bt_classic_pairing` | Panasonic (Technics) (active) |
| [tedee Bridge](tedee-bridge.md) | Wi-Fi/LAN | Spec Available (untested) | `cloud_account` | tedee (active) |
| [tedee smart lock](tedee-smart-lock.md) | BLE | Spec Available (untested) | `cloud_account` | tedee (active) |
| [TEMPUR-Ergo Wi-Fi bed base](tempur-ergo-bed.md) | Wi-Fi/LAN (UDP) | Spec Available (untested) | `softap_http` | Tempur-Pedic (active) |
| [Tesla Powerwall](tesla-powerwall.md) | Wi-Fi/LAN | Identify-only (untested) | `softap_http` | Tesla (active) |
| [Thermacell LIV hub](thermacell-liv.md) | Wi-Fi (cloud) and BLE setup | Identify-only (untested) | `ble_provisioning` | Thermacell (active) |
| [Thingino cameras](thingino-cameras.md) | Wi-Fi/LAN | Spec Available (untested) | `softap_http` | Thingino project (active) |
| [Tidbyt LED display](tidbyt-display.md) | Wi-Fi/LAN and BLE setup | Identify-only (untested) | `ble_provisioning` | Tidbyt (active) |
| [Tineco floor washers and vacuums](tineco-life.md) | BLE | Identify-only (untested) | `ble_provisioning` | Tineco (active) |
| [Trane and American Standard thermostats](trane-american-standard.md) | BLE | Identify-only (untested) | `ble_provisioning` | Trane Technologies (active) |
| [Turn Touch remote](turn-touch-remote.md) | BLE | Spec Available (untested) | `ble_direct` | Turn Touch (active) |
| [UAFX guitar pedals](uafx-pedals.md) | BLE | Identify-only (untested) | `ble_direct` | Universal Audio (active) |
| [AmpliFi mesh routers](ubiquiti-amplifi.md) | BLE | Identify-only (untested) | `ble_provisioning` | Ubiquiti (active) |
| [UBTECH uKit and Jimu](ubtech-ukit.md) | BLE and Classic | Identify-only (untested) | `ble_direct` | UBTECH (active) |
| [Ultimate Ears BOOM speakers](ue-boom-speaker.md) | BLE and Bluetooth Classic (SPP) | Spec Available (untested) | `bt_classic_pairing` (medium) | Ultimate Ears (Logitech) |
| [ULTRALOQ smart locks](ultraloq-xthings.md) | BLE | Identify-only (untested) | `cloud_account` (medium) | Xthings (U-tec) |
| [Unit 1 smart helmets and lights](unit1-smart-helmets.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Unit 1 |
| [Vaultek Bluetooth safes](vaultek-smart-safe.md) | BLE | Identify-only (untested) | `ble_direct` (low) | Vaultek Safe |
| [VELUX ACTIVE gateway](velux-active-gateway.md) | Wi-Fi (HomeKit) | Identify-only (untested) | `cloud_account` (medium) | VELUX (made by Netatmo) |
| [Vera home controllers](vera-controller.md) | LAN (HTTP) | Identify-only (untested) | `wired` (medium) | Vera Control (Ezlo Innovation) |
| [Vitruvian V-Form and Trainer+](vitruvian-cable-trainers.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Vitruvian |
| [Voltronic Axpert and SmartESS inverters](voltronic-axpert.md) | Serial (RS232), Wi-Fi plug | Identify-only (untested) | `wired` (medium) | Voltronic Power |
| [Votol EM motor controllers](votol-controller.md) | Serial (UART), CAN | Spec Available (untested) | `wired` (medium) | Votol (SiAECOSYS) |
| [VOX Adio amplifiers](vox-adio-amps.md) | BLE (MIDI), USB MIDI | Spec Available (untested) | `ble_direct` (medium) | VOX (KORG) |
| [Wahoo KICKR trainers and bikes](wahoo-kickr.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Wahoo Fitness |
| [WARN HUB Wireless Receiver and ZEON XP](warn-winch-hub.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | WARN Industries |
| [Whalen Bluetooth electric fireplace](whalen-fireplace-ble.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Whalen Furniture |
| [Whirlpool connected appliances](whirlpool-appliances.md) | Wi-Fi and BLE, set-up only | Identify-only (untested) | `softap_http` (medium) | Whirlpool |
| [Whistle pet trackers](whistle-gps.md) | BLE (first model: Bluetooth Classic) | Identify-only (untested) | `ble_provisioning` (low) | Whistle Labs (Mars Petcare) |
| [WHOOP strap (4.0, 5.0 and MG)](whoop-band.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | WHOOP |
| [WiFi UAV toy drones](wifi-uav-drones.md) | Wi-Fi (UDP) | Spec Available (untested) | `softap_udp` (medium) | Various (WiFi UAV app) |
| [WiiM and LinkPlay streamers](wiim-linkplay.md) | Wi-Fi (HTTPS) | Spec Available (untested) | `ble_provisioning` (medium) | LinkPlay |
| [Wilson X Connected Basketball](wilson-x-basketball.md) | BLE | Identify-only (untested) | `ble_direct` (low) | Wilson (SportIQ sensor) |
| [Winix air purifiers](winix-air-purifiers.md) | Wi-Fi (cloud) | Spec Available (untested) | `softap_http` (medium) | Winix |
| [Wonder Workshop Dash, Dot and Cue](wonder-workshop-robots.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Wonder Workshop |
| [WYBOT pool robots](wybotics-pool-robot.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Wybotics |
| [Xiaomi bands and watches (Mi Fitness)](xiaomi-wear-bands.md) | BLE, Bluetooth Classic serial | Spec Available (untested) | `cloud_account` (low) | Xiaomi |
| [Xiongmai cameras and recorders](xiongmai-dvrip-cameras.md) | LAN (DVRIP, TCP 34567) | Spec Available (untested) | `wired` (medium) | Hangzhou Xiongmai (XM, JFTech) |
| [xTool laser cutters](xtool-lasers.md) | Wi-Fi (HTTP, WebSocket, UDP search) | Spec Available (untested) | `wired` (low) | Makeblock (xTool) |
| [Yamaha digital pianos (Smart Pianist)](yamaha-smart-pianist-pianos.md) | BLE MIDI, network MIDI, USB MIDI | Spec Available (untested) | `ble_direct` (medium) | Yamaha |
| [YESOUL exercise bikes](yesoul-fitness-bikes.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | YESOUL |
| [YoLink Local Hub](yolink-local-hub.md) | LAN (HTTP, MQTT) | Spec Available (untested) | `wired` (medium) | YoSmart |
| [Yoto players](yoto-players.md) | Wi-Fi (HTTP, set-up only) | Spec Available (untested) | `softap_http` (medium) | Yoto |
| [Zepp sports sensors (Zepp 1 and Zepp 2)](zepp-play-sensors.md) | BLE (Zepp 2), Bluetooth Classic (Zepp 1) | Spec Available (untested) | `ble_direct` (medium) | Zepp Labs |
| [Zero electric motorcycles](zero-motorcycles.md) | BLE and Bluetooth Classic (SPP) | Identify-only (untested) | `ble_direct` (medium) | Zero Motorcycles |
| [ZHIYUN camera gimbals](zhiyun-gimbal.md) | BLE | Spec Available (untested) | `ble_direct` (medium) | Guilin Zhishen (ZHIYUN) |
| [Zooz Z-Box Hub](zooz-zbox-hub.md) | LAN (HTTP) | Spec Available (untested) | `softap_http` (medium) | Zooz (built with Fibaro) |
| [ZWO Seestar smart telescopes](zwo-seestar.md) | Wi-Fi (TCP JSON), BLE for set-up | Spec Available (untested) | `softap_http` (medium) | ZWO |
| [Dimplex Flame Connect electric fires](dimplex-flame-connect.md) | BLE | Spec Available (untested) | PIN bond; BLE Wi-Fi setup | Glen Dimplex |
| [Fibaro Home Center and Nice Yubii Home hubs](fibaro-home-center.md) | LAN (HTTP) | Spec Available (untested) | Cable or setup AP; hub login | Fibar Group |
| [Hunter SIMPLEconnect Wi-Fi ceiling fans (Wi-Fi setup)](hunter-simpleconnect-fan.md) | Wi-Fi (HTTP) | Identify-only (untested) | Setup AP, account | Hunter Fan Company |
| [Instant Pot Wi-Fi cookers (Bluetooth setup)](instant-pot-wifi-setup.md) | BLE | Identify-only (untested) | BLE Wi-Fi setup, account | Instant Brands |
| [LiTime and HQST Bluetooth solar chargers](litime-solar-mppt.md) | BLE | Spec Available (untested) | None | LiTime |
| [Raymarine Wi-Fish and Dragonfly Pro sonars](raymarine-wifish.md) | Wi-Fi (UDP multicast) | Spec Available (untested) | Join its own Wi-Fi | Raymarine |
| [Risco alarm panels](risco-panel.md) | LAN (TCP) | Spec Available (untested) | Installer access code | Risco Group |
| [Robo Wunderkind](robo-wunderkind.md) | BLE | Spec Available (untested) | None (BLE direct) | Robo Wunderkind |
| [Samsung Galaxy Buds](samsung-galaxy-buds.md) | Bluetooth Classic (RFCOMM) | Spec Available (untested) | Bluetooth pairing | Samsung Electronics |
| [Sena smart cycling helmets](sena-cycling-helmet.md) | BLE | Identify-only (untested) | App config; classic-BT audio | Sena Technologies |
| [Sennheiser MOMENTUM and ACCENTUM headphones](sennheiser-momentum.md) | Bluetooth Classic (RFCOMM) | Identify-only (untested) | Bluetooth pairing | Sennheiser (Sonova) |
| [Sensibo air conditioner controllers (Wi-Fi setup)](sensibo-wifi-setup.md) | Wi-Fi (HTTP), BLE | Identify-only (untested) | Setup AP or BLE, account | Sensibo |
| [SIG Sauer T200 and T300 smart targets](sig-sauer-smart-targets.md) | BLE | Spec Available (untested) | None | SIG Sauer |
| [SimpliSafe outdoor camera and base station](simplisafe.md) | BLE | Identify-only (untested) | BLE onboarding | SimpliSafe |
| [SofaBaton U1, U2 and U3 remotes](sofabaton-u-remotes.md) | BLE | Spec Available (untested) | None | SofaBaton |
| [SofaBaton X1, X1S and X2 remote hubs](sofabaton-x-hub.md) | LAN (UDP and TCP) | Spec Available (untested) | Vendor app once | SofaBaton |
| [SolarLife Bluetooth solar chargers](solarlife-mppt.md) | BLE | Spec Available (untested) | None | SolarLife |
| [Sure Petcare Wi-Fi feeder (Wi-Fi setup)](sure-petcare-wifi-setup.md) | Wi-Fi (HTTP) | Identify-only (untested) | Setup AP, account | Sure Petcare |
| [Toniebox 2 and Toniebox Lite (Bluetooth setup)](toniebox-2.md) | BLE | Identify-only (untested) | BLE Wi-Fi setup, account | tonies |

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
