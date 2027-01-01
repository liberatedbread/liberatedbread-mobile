# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- **323 more devices from the research archive that had no spec.** None was tried on our
  hardware, each fact is graded, and each page has a "How sure are we?" section. Every one of these
  specs was then re-checked against its primary source (decompiled app, cloned client, capture or
  manual) before merge, and the errors that check found were corrected.
  `abode-cam-3`, `abode-lock`, `aicare-ble-tpms`, `alivecor-kardia`, `alpicool-car-fridge`,
  `amazon-eero`, `amazon-halo`, `ambient-weather-console`, `anker-solix-ble`, `anker-solix-modbus`,
  `anycubic-kobra-lan`, `aosmith-icomm`, `apera-zentest`, `audio-pro-linkplay`, `aventon-ebike`,
  `basis-peak`, `beats-headphones`, `bedjet`, `beha-ble-heater`, `bestway-layz-spa`,
  `birdfy-feeder`, `blackstar-beam`, `blink-camera`, `bluesound-bluos`,
  `bmw-motorrad-connectedride`, `bold-smart-lock`, `bond-bridge`, `bosch-leveling-lasers`,
  `bose-bmap-headphones`, `boss-katana-gen3`, `bowers-wilkins-headphones`, `br-ky-ble-tpms`,
  `bryton-gardia-radar`, `canon-eos-ble`, `cardo-intercom`, `catlink-pet-devices`,
  `celestron-origin`, `chargepoint-home-flex`, `chatillon-dfii-force-gauge`, `circular-ring`,
  `control4-director`, `core-body-temperature-sensor`, `cosmo-connected-lights`, `cowboy-ebike`,
  `creality-wifi-box`, `cricut-bluetooth-cutters`, `deeper-sonar`, `deltadore-tydom`, `denon-heos`,
  `dimplex-flame-connect`, `dji-drones-ble`, `dlink-dcs-cameras`, `dlink-mydlink-home`,
  `dometic-cfx3-cooler`, `domyos-bikes-ellipticals`, `dormakaba-bluetooth-lock`,
  `dreame-mova-robots`, `dremel-digilab-3d-printers`, `dreo-wifi-setup`, `ecobee-ble-setup`,
  `ecovacs-deebot-setup`, `ecowater-ayla-wifi-setup`, `edifier-connect-audio`,
  `edimax-ic-3115w-camera`, `edimax-smart-plug`, `ednet-cube-move-camera`, `ednet-power-gateway`,
  `eight-sleep-pod`, `elite-smart-trainers`, `elvie-pump`, `eqiva-bluetooth-smart-lock`,
  `eufy-clean-robots`, `evolve-skateboards`, `ezlo-hub`, `faba-story-player`, `fanlamp-ble-adv`,
  `fender-mustang-gt-amps`, `fibaro-home-center`, `fireboard-thermometers`, `firewalla-ble-setup`,
  `fixd-car-sensor`, `flashforge-3d-printers`, `flipr-pool-analyser`, `fluval-connect-lights`,
  `fluval-smart-lights`, `fobo-tire-pressure-sensors`, `foresight-mach-2-radar`,
  `fujifilm-x-gfx-cameras`, `galcon-gl6100bt`, `gardena-smart-gateway`, `ge-appliances-gea-serial`,
  `generac-mobile-link`, `genie-aladdin-connect`, `giant-ridecontrol`, `gigaset-elements`,
  `glinet-routers`, `gloryfit-band`, `gopro-camera`, `growatt-inverter`, `happiest-baby-snoo`,
  `harvia-xenio-wifi`, `hayward-eyespool`, `hive-home`, `hobot-window-robot`, `hohem-gimbal`,
  `hollyland-wireless-video`, `holystone-drone`, `honeywell-resideo-thermostat`,
  `hotone-ampero-control`, `hp-sprocket`, `hpe-instant-on`, `huawei-hilink-router`,
  `hubble-motorola-monitor`, `hubitat-hub`, `humane-ai-pin`, `hunter-douglas-powerview`,
  `hunter-douglas-powerview-hub`, `hunter-douglas-tuiss`, `hunter-simpleconnect-fan`,
  `husqvarna-automower`, `huum-sauna`, `iconsole-fitness-equipment`, `igloohome-smart-lock`,
  `ilockit-bike-lock`, `innovv-dashcam`, `instant-pot-wifi-setup`, `instax-link`, `iseo-argo-ble`,
  `ismartgate`, `jabra-elite-10`, `jackery-power-station`, `jacuzzi-smarttub`, `jawbone-up`,
  `jbl-headphones`, `jbl-partybox`, `jooki-speaker`, `karcher-smart-control-washers`,
  `kef-ls50-wireless-lsx`, `keurig-remote-brew`, `kosmos-robotics`, `kwikset-halo-aura`,
  `la-marzocco-espresso`, `laserpecker-engravers`, `lattis-ellipse`, `ledlenser-connect`,
  `leggett-platt-bed`, `lego-powered-up`, `level-lock`, `levelmatepro-rv`,
  `leviton-decora-smart-wifi`, `lifespan-fitness-equipment`, `lightmode-helmet`,
  `linak-bed-control`, `linka-bike-lock`, `litime-solar-mppt`, `livall-helmet`, `living-ai-aibi`,
  `lockly-smart-lock`, `logitech-circle`, `loqed-smart-lock`, `love-spouse-toys`, `lovense-toys`,
  `lumos-helmet`, `lunii-flam`, `lutron-radiora2`, `macrovideo-v380-camera`,
  `magicshine-legacy-lights`, `magicshine-seemee`, `magicshine-velo-link`, `mahle-ebikemotion`,
  `makeblock-mbot`, `mammotion-luba`, `masterbuilt-smoker`, `masterlock-vault`,
  `maytronics-dolphin-legacy`, `maytronics-dolphin-plus`, `meatstick-thermometer`,
  `melitta-barista-smart`, `mertik-maxitrol-fireplace`, `mevo-live-cameras`, `microair-easytouch`,
  `microbot-push`, `miele-home`, `miku-baby-monitor`, `minn-kota-ipilot`, `misfit-wearables`,
  `misty-robotics-misty-ii`, `mitsubishi-ma-touch-ble`, `mobvoi-ticwatch`, `moen-flo`,
  `molekule-air`, `motorline-gate`, `myq-chamberlain`, `mysa-thermostat`, `mysmartblinds`,
  `nanit-camera`, `nanoleaf`, `napoleon-efire`, `narwal-robot`, `nebula-projectors`, `nello-one`,
  `neo-smart-blinds-blue`, `neo-smart-blinds-controller`, `nespresso-smart`,
  `netatmo-homekit-devices`, `nextbase-dashcam`, `nice-it4wifi`, `nike-adapt`,
  `nikon-snapbridge-cameras`, `ninja-woodfire-grill`, `norman-shadeauto-hub`, `nux-mighty-amps`,
  `oase-fm-master-egc`, `okin-smart-bed`, `onkyo-eiscp-receivers`, `openipc-cameras`,
  `osim-massage-devices`, `owl-labs-meeting-owl`, `panasonic-comfort-cloud-adapter`,
  `panasonic-lumix-cameras`, `pentair-erie-softener`, `perfect-company-scales`, `petcube-cameras`,
  `petlibro-lite-feeders`, `petnet-smartfeeder-v2`, `petoi-bittle`, `philips-smartsleep-headband`,
  `pin-genie-smart-lock`, `plejd-mesh`, `plume-labs-flow`, `polar-heart-rate-sensors`,
  `polaroid-hi-print-gen2`, `positive-grid-spark`, `potensic-atom-drones`, `qicycle-electric-bikes`,
  `qolsys-iq-panel`, `raymarine-wifish`, `redarc-redvision`, `revolv`, `rheem-econet`,
  `richmat-bed`, `ricoh-theta`, `ringconn-ring`, `risco-panel`, `robo-wunderkind`,
  `rollease-acmeda-automate`, `samsung-galaxy-buds`, `sena-cycling-helmet`, `sengled-g4`,
  `sengled-pulse`, `sennheiser-momentum`, `sense-energy-monitor`, `sensibo-wifi-setup`,
  `sharkclean-robot`, `shimano-etube`, `sig-sauer-smart-targets`, `silvercrest-ssg500a1`,
  `simplisafe`, `sofabaton-u-remotes`, `sofabaton-x-hub`, `solarlife-mppt`, `solarman-logger`,
  `sole-fitness-equipment`, `solem-bluetooth-watering`, `sony-alpha-camera`, `sony-lspx-102e26`,
  `soundbrenner-pulse`, `spanet-spa`, `subzero-wolf-cove-ble`, `sunpower-pvs`,
  `sure-petcare-wifi-setup`, `sysgration-ble-tpms`, `tablo-dvr`, `tacx-smart-trainers`,
  `technics-audio`, `tedee-bridge`, `tedee-smart-lock`, `tempur-ergo-bed`, `tesla-powerwall`,
  `thermacell-liv`, `thingino-cameras`, `tidbyt-display`, `tineco-life`, `toniebox-2`,
  `trane-american-standard`, `turn-touch-remote`, `uafx-pedals`, `ubiquiti-amplifi`, `ubtech-ukit`,
  `ue-boom-speaker`, `ultraloq-xthings`, `unit1-smart-helmets`, `vaultek-smart-safe`,
  `velux-active-gateway`, `vera-controller`, `vitruvian-cable-trainers`, `voltronic-axpert`,
  `votol-controller`, `vox-adio-amps`, `wahoo-kickr`, `warn-winch-hub`, `whalen-fireplace-ble`,
  `whirlpool-appliances`, `whistle-gps`, `whoop-band`, `wifi-uav-drones`, `wiim-linkplay`,
  `wilson-x-basketball`, `winix-air-purifiers`, `wonder-workshop-robots`, `wybotics-pool-robot`,
  `xiaomi-wear-bands`, `xiongmai-dvrip-cameras`, `xtool-lasers`, `yamaha-smart-pianist-pianos`,
  `yesoul-fitness-bikes`, `yolink-local-hub`, `yoto-players`, `zepp-play-sensors`,
  `zero-motorcycles`, `zhiyun-gimbal`, `zooz-zbox-hub`, `zwo-seestar`.

- **124 more devices from the research archive that had no spec.** As in the first batch, none was
  tried on our hardware, each fact is graded, and each page has a "How sure are we?" section.
  `aiper-pool-robot`, `amazon-echo-dot`, `apple-airplay-raop`, `atc-ble-oepl`, `atmotube-pro`,
  `atmotube-pro-2`, `aura-digital-frame`, `avm-fritzbox`, `awox-eglo-connect`, `baseus-x1-pro`,
  `beyond-power-voltra`, `blipblox`, `brivo-mobile-key`, `broadlink-rm4`, `bwt-pool-robot`,
  `cambridge-audio-streammagic`, `canary-camera`, `carrier-infinity`, `casio-watches`,
  `cielo-mrcool-smarthvac`, `colmi-yawell-rings`, `coros-pace-3`, `delonghi-pinguino-ble-remote`,
  `dexcom-g7`, `dji-osmo`, `dymo-labelwriter-550`, `echonet-lite`, `elegoo-sdcp-printer`,
  `eq3-max-cube`, `escea-fireplace`, `eufy-t9140-scale`, `eufy-t9170-thermometer`,
  `eufy-t9201-blood-pressure`, `eve-matter`, `eyezon-envisalink`, `ezviz-camera`,
  `fender-tone-master-pro`, `fermob-linkio-lamps`, `flywheel-home-bike`, `furrion-rv`,
  `futurehome-charge`, `futurehome-smarthub`, `garmin-wearables`, `ge-itwinkle`, `ge-itwinkle-wifi`,
  `gicisky-esl`, `glowforge-forgefirm`, `google-wifi-onhub`, `homematic-ip`, `homerunpet-appliances`,
  `huawei-sun2000`, `huawei-watch-fit-4`, `hubspace-afero`, `iammeter-energy`, `ifit-fitpro`,
  `ifreqtech-wm500`, `ikea-dirigera`, `jibo-robot`, `lenovo-hybrid-watches`, `lg-netcast`,
  `lg-soundbar`, `lg-thinq`, `linksys-velop`, `loops-lab`, `lume-control-mesh-lights`, `lume-cube`,
  `lume-cube-panel-pro`, `mayfield-kuri`, `mellow-sous-vide`, `melnor-raincloud`,
  `microsoft-xbox-smartglass`, `mill-heat`, `muse-headband`, `nixplay-frame`, `noke-padlock`,
  `nothing-cmf-buds`, `novatek-dashcam`, `openepaperlink-ap`, `paradox-ip-module`,
  `petkit-ble-accessories`, `petkit-wifi-appliances`, `phomemo-label-printers`, `poshiji-esl`,
  `powerup-3-paper-airplane`, `pppp-p2p-camera`, `pure-electric-scooter`, `qingping-private-mqtt`,
  `rademacher-homepilot`, `ring-doorbell`, `rokid-glasses`, `ryze-tello`, `salus-it600`,
  `senec-home-v3`, `skybell-chime`, `skybell-doorbell`, `somfy-ble-motor`, `sony-headphones-mdr`,
  `sony-ps4-second-screen`, `span-panel`, `starlink-dish`, `steelseries-free`, `sungrow-winet`,
  `super73-ebike`, `tapplock`, `tesla-vehicle-ble`, `therabody-theragun`, `tplink-archer-routers`,
  `tplink-deco`, `typhur-sync-gold`, `uplift-desk-ble`, `upright-go`, `urtopia-ebike`,
  `viatom-o2ring`, `wd-mycloud`, `worx-landroid`, `xbloom-ble`, `yamaha-musiccast`, `yamaha-ynca`,
  `yi-home-camera`, `zeemote-js1`, `zendure-solarflow`, `zeo-sleep-manager`, `zhsunyco-easytag-esl`,
  `zhsunyco-wolink-esl`.
- **More facts for 19 existing specs** from research that had not been checked against them. The
  Lippert spec also gets back the blocks it was first published without. Its cipher constants stay out.
  `airthings-wave-family`, `apple-airpods-pro-3-aap`, `brother-embroidery-lan`,
  `casambi-evolution-ble`, `enphase-iqbattery-ble`, `eufymake-e1`, `fichero-d11-printer`,
  `ikea-tradfri-gateway`, `laifen-wave-tb92`, `lippert-onecontrol-ble`, `neeo-brain`,
  `nest-learning-thermostat-gen2-nolongerevil`, `rain-bird`, `roku-ecp`, `sengled-wifi-bulb`,
  `somfy-tahoma-developer-mode`, `sonoff-ewelink-lan`, `tplink-kasa-smart-plug`, `tplink-tapo-klap`.

- **115 devices from the research archive that had no spec.** None was tried on our hardware. Each fact is
  graded `reported` or `hypothesis`, and each page has a "How sure are we?" section naming the weak
  points. Uncertain commands that move, heat, unlock or erase something are not bound to a control. Some
  specs only identify the device, because nothing more is known or the schema cannot carry the rest.
  `ampler-ebike`, `ankuoo-neo`, `apsystems-ecu`, `asus-router`, `balboa-spa`, `beewi-bt-toys`,
  `blackvue-dashcam`, `boogey-lights-gen1`, `boogey-lights-gen2`, `bosch-home-connect`,
  `bowflex-c6-schwinn-ic4`, `braven-ready-speakers`, `brmesh`, `brother-scanncut`, `daly-bms`,
  `danfoss-eco-ble`, `davis-airlink`, `davis-weatherlink-live`, `decent-espresso-de1`,
  `delonghi-coffee-link`, `difluid-microbalance`, `difluid-r2-extract`, `drayton-wiser`,
  `dreem-2-headband`, `ecowitt-gateways`, `epever`, `eufy-security`, `fellow-stagg-ekg`,
  `fellow-stagg-ekg-pro`, `flightscope-mevo-gen2`, `gametel-gamepad`, `gardena-bluetooth`,
  `garmin-varia`, `ge-cync-xlink-wifi`, `gecko-spa`, `goal-zero-alta-fridge`, `goal-zero-yeti`,
  `goodwe-inverter`, `gopoint-bt1`, `green-throttle-atlas`, `hatch-rest`, `horizon-fitness-equipment`,
  `hoymiles-dtu`, `icade-controllers`, `imou-camera`, `intex-spa`, `iqair-airvisual-pro`, `jk-bms`,
  `jura-smart-connect`, `kano-4sb`, `kestrel-4500bt`, `kinetic-inride`, `lametric-time`,
  `lascar-el-bt-2`, `lennox-icomfort`, `libratone-zipp`, `lifescan-onetouch-select-plus-flex`,
  `linak-idasen`, `litime-bluetooth-battery`, `meater-2-plus`, `meater-probe`, `melnor-bluetooth`,
  `metawatch-sw12`, `microsoft-band`, `mitsubishi-kumo`, `moga-controllers`, `motionblinds`,
  `motiv-ring`, `mycoolman-mcmr-fridge`, `neeo-brain`, `nest-protect`, `neurometrix-quell`,
  `ouya-controller`, `owlet-smart-sock-2`, `parrot-flower-power`, `parrot-minidrones`,
  `petkit-eversweet`, `philips-sonicare`, `phin-pool-monitor`, `pit-boss-grills`, `playbulb`,
  `polaroid-instant-cameras`, `polaroid-zip`, `qstarz-bt-q1000x`, `rain-bird`, `rainforest-eagle-200`,
  `ray-ban-meta-gen2`, `recon-snow2-hud`, `renpho-qn-scale`, `roca-inwash-toilet`, `roli-blocks`,
  `schlage-sense-pro`, `seplos-bms-v2`, `seplos-bms-v3`, `shelly`, `sleep-number-sleepiq`,
  `sma-webconnect`, `somfy-mylink`, `sonos`, `sony-ericsson-liveview`, `sony-smartwatch-sw2`,
  `sphero-classic`, `suunto-watch`, `swimmo-watch`, `tesla-wall-connector`, `trace-snow-tracker`,
  `trackr-bravo-pixel`, `tractive-motion`, `vestaboard`, `wahoo-kickr-headwind`, `wallbox-pulsar`,
  `wink-hub`, `withings-steel-hr`, `wowwee-mip`, `zwift-controllers`.

- **Beurer BM69 / Series 800 blood pressure monitor** (`beurer-bm69-blood-pressure`): stored readings
  for both users over the standard profile, and the setup steps. Not tried on hardware.

- **`client_hosted_services`**: services the phone serves and the device uses, such as a clock the
  device reads from the phone. The Beurer BM69 and BM92, PineTime and Pebble specs use it. For the
  Beurer monitors it is marked `unknown`: the vendor app offers the clock, but nothing shows the
  monitors asking for it.

- **Facts the mobile app had to hard-code or guess.** Pixel layouts and uploads for `coolledx-led-sign`
  and `pix-backpack`; the opening messages and ability JSON for `meizu-myvu-glasses`; the Wi-Fi setup
  commands for `magic-home-zengge-wifi`; the advertisement layout for `ge-cync-ble-mesh`; job order and
  status bits for `cat-printer` and `fichero-d11-printer`; print commands for `brother-ql-1110nwb`; the
  image layout for `even-g1-glasses`; and how to tell a v6 bridge for `limitlessled-milight-bridge`.

- **eufyMake E1 hotspot**: the network name, password rule, purple ready light and 5 GHz option, from the
  vendor's offline-use guide. How a client talks to the printer over it is still unknown.

- **Five products whose app was withdrawn**, read out of the old Android apps. None was tried on
  hardware. The formats have worked examples in `tests/test_app_review_specs.py`.
  - **PulsePet GoBone dog toy** (`pulsepet-gobone`): driving, automatic play and versions.
  - **Earin M-2 earbuds** (`earin-m2`): battery, name, version and sound settings, reading only.
  - **Cerevo XON SNOW-1 snowboard bindings** (`cerevo-xon-snow-1`): load, flex and motion as raw
    numbers, and the light and power settings.
  - **BlueSmart mia 2 baby bottle sleeve** (`bluesmart-mia-2`): current and stored feeds, battery.
  - **Nuheara IQbuds** (`nuheara-iqbuds`): battery, versions and sound settings, reading only.

- **XYAO LED matrix** (`xyao-led-matrix`): power, brightness, clear and picture uploads for the
  64x16 panel, from the open-source client. The panel needs a handshake that has to be recorded
  from the owner's own app. Not tried on hardware.

- **More of the LED panel protocols.** SPOTLED: text laid out by the panel itself. iDotMatrix: raw
  RGB frames, the text layout and what the replies mean. iPixel Color: the firmware version query,
  and the reset for a forgotten password from an FCC manual. SP107E / SP110E: the check replies and
  status layouts. Magic Display: worked examples for bitmaps and encryption.

- **"Which Dream Skin do I have?"** in the LEDs2RAVE4 / Lunchbox guide. The brand covers three
  products that do not share a protocol.

- **Products whose maker, service or app is gone or going**, from public open-source
  clients. None was tried on hardware by this project. The formats have worked examples in
  `tests/test_dead_product_specs.py`.
  - **Google Clips camera** (`google-clips`): pairing, capture and picture downloads with no
    Google app or account.
  - **Samsung Gear VR controller** (`samsung-gear-vr-controller`): touchpad, buttons and
    motion at 206 samples a second.
  - **Tile trackers** (`tile-trackers`): ringing without the Tile app, which is being closed.
    Each Tile's key has to be fetched from the account once.
  - **IKAWA Home coffee roaster** (`ikawa-home-roaster`): profiles and live readings. The app
    is promised only until 31 December 2026.
  - **Plum Lightpad** (`plum-lightpad`): Wi-Fi set-up over Bluetooth, control, events and
    factory reset without the dead cloud.
  - **Kamado Joe iKamand** (`kamado-joe-ikamand`): set-up, temperatures and cooks.
  - **Samsung SmartCam** (`samsung-smartcam-snh`): set-up from new, movement and settings.
    The path of the video stream is not recorded.
  - **SanDisk Connect Wireless Stick** (`sandisk-connect-wireless-stick`): files over WebDAV.
  - **Levi's jacket with Jacquard by Google** (`levis-jacquard-jacket`): the threads in the
    cuff and the light.
  - **Sevenhugs Smart Remote** (`sevenhugs-smart-remote`, identify-only): pairing, encryption
    and buttons that call local addresses.
  - **Lockitron Bolt** (`lockitron-bolt`): lock and unlock, for owners who still have their
    access key.
  - **Martian Notifier watch** (`martian-notifier`): battery, version, clock and date.
    Notifications are still open.
  - **Autarco solar inverters** (`autarco-inverter-modbus`): Modbus TCP without the paid
    monitoring site.
  - **Airzone** (`airzone-local-api`) and **Grizzl-E EV chargers** (`grizzl-e-ev-charger`):
    the free local interface next to a cloud that now costs money.
  - **Flame Boss controllers** (`flame-boss-controllers`): temperatures, target and alarms
    over the controller's own MQTT broker, from the maker's notes.
  - **Tank Utility / Generac propane monitor** (`tank-utility-monitor`, identify-only): what a
    server of your own has to answer now that the service is closed.
  - **ActronConnect module** (`actronconnect-module`): readings only. No local way to change
    anything is known.

- **`GAPS.md` lists discontinued products without a spec**: how to find each one, what is
  known, what is missing, and what to write down if you own one.

- **Zepp 2 swing sensor notes** (`research-notes/zepp-swing-sensors.md`): how it advertises,
  its services, message frame and first requests, from a live sensor. Reading a swing is
  still open.

- **Anova Precision Oven, original and 2.0** (`anova-precision-oven`): Anova's documented cloud
  connection with an access token, oven state, stop, start and temperature unit, plus the local
  route known for the original oven. Not tried on an Anova oven.

- **NETGEAR Nighthawk and Orbi routers** (`netgear-soap-routers`): the local SOAP API for
  attached devices, traffic meter, blocking a device, guest Wi-Fi and restart. The exact-version
  Orbi RBR20 spec stays as it is. Not tried on a NETGEAR router.

- **Meshtastic LoRa radios** (`meshtastic-radio`): Bluetooth service, PIN pairing, the state
  download, the message fields a client needs, and the USB serial and TCP framing. Not tried on
  a Meshtastic radio.

- **Arlo battery cameras with your own base station** (`arlo-pro-base-station-cameras`):
  joining, message framing, motion and battery reports, arming and the local video stream. Not
  tried on an Arlo camera.

- **Bluetooth Mesh lights** (`bluetooth-mesh-light`): added how the Sengled B1C-NB7 plug reports
  power, read from Sengled's app. Not tried on a Sengled plug.

- **Honeywell HPA250B Bluetooth air purifier** (`honeywell-hpa250b`): power, fan modes, VOC and
  pollen modes, timer and panel light, with state and filter life. Not tried on an HPA250B.

- **NutriBullet Balance (NB-205) blender** (`nutribullet-balance`): the built-in scale and the
  blend and motor status. Blend profiles are included as advanced commands, because they can run
  the motor and no stop command is known. Not tried on a Balance.

- **Air Mentor Pro (8096-AP) air monitor** (`air-mentor-pro`): CO2, PM2.5, PM10, volatile
  compounds, temperature and humidity, all from its broadcasts. Not tried on an Air Mentor.

- **Oregon Scientific Weather@Home stations (EMR211, RAR213HG, BAR218HG)**
  (`oregon-weather-at-home`): indoor and outdoor temperature and humidity, highs and lows,
  hourly history and battery. Not tried on a Weather@Home station.

- **Grundfos ALPHA3 heating pump** (`grundfos-alpha3`): flow, head, power, speed, energy and
  running time. Changing the mode is described but not offered as a control. Not tried on an
  ALPHA3.

- **Logitech POP Home Switch without its hub or cloud** (`logitech-pop-switch`): presses from
  the button's broadcast, and single, double and long presses over a connection. Not tried on a
  POP switch.

- **Duravit SensoWash Starck f shower toilet** (`duravit-sensowash-starck-f`): wash, dryer,
  flush, lid and settings, and whether someone is seated. A button on the toilet hands out the
  key. Not tried on a SensoWash.

- **Geberit AquaClean shower toilets (Mera, Sela, Tuma, Cama)** (`geberit-aquaclean`): stop,
  shower, dryer, lid and odour extraction, with the state messages. The Alba is not covered. Not
  tried on an AquaClean.

- **OOLER bed heating and cooling** (`ooler-sleep-system`): power, pump mode, temperature,
  cleaning, water level and room readings, with the weekly schedule's layout. Not tried on an
  OOLER.

- **Eaton HALO Home lights** (`eaton-halo-home`): brightness and colour temperature over their
  Bluetooth mesh, without the cloud once the passphrase is saved. Not tried on a HALO Home
  light.

- **Flexwarm / 8K heated coat** (`flexwarm-8k-heated-coat`): target temperature for each zone,
  zone choice, power off, battery and temperatures. The coat's own presets are read, and the
  spec stops at 45 °C. Not tried on a Flexwarm coat.

- **Härkila HEAT Control clothing** (`harkila-heat-control`): pairing with a key the client
  makes up, target temperature from 30 to 53 °C, heat on and off, and the garment's replies. Not
  tried on a Härkila garment.

- **Keis iControl heated clothing controller** (`keis-icontrol`): off, low, medium and high, the
  current level, and the button press that adds a new phone. Not tried on a Keis controller.

- **Hotronic XLP BT packs for heated socks and foot warmers** (`hotronic-xlp-bt`): heat
  settings, off, battery, state, charging and flashing the lights. Storage mode is marked
  advanced because it heats to empty the battery. Not tried on a Hotronic pack.

- **Digitsole Warm Series V7 heated insoles** (`digitsole-warm-series`): start at 20 to 45 °C,
  stop, timer, targets and the battery of each side. Not tried on a pair of Digitsole insoles.

- **First-generation clim8 heated clothing (Clim8 and Glove8)** (`clim8-core8-glove8`):
  temperature, heater and battery messages, and sleep for gloves. Not tried on a clim8 garment.

- **Second-generation clim8 heated clothing (Power8 and core8+)** (`clim8-power8`): temperature,
  power, humidity, heat mode and timer readings, sleep and wake, and how to change the mode
  safely. Not tried on a clim8 garment.

- **ThermaCELL ProFLEX Heated Insoles and Heat Pack** (`thermacell-heated-insoles`): heat
  levels, PIN, charging and battery for the insoles and the pocket warmer. They keep heating
  when the app closes. Not tried on a ThermaCELL.

- **Quanta Vici Smart Heated Gloves** (`quanta-vici-heated-gear`): target temperature, heat
  levels, measured temperature, battery and charge state. Off in temperature mode is a 20 °C
  target, so the heater may still run in the cold. Not tried on a Quanta Vici glove.

- **Heatlover Heated Clothing** (`heatlover-heated-gear`): on, off, temperatures from 38 to 55
  °C, motion detection and status for up to three heaters. Not tried on a Heatlover garment.

- **WARMFT Heated Gear** (`warmft-heated-gear`): temperature, duration, off and status for
  heated socks, clothing and accessories with one or two zones. Not tried on a WARMFT product.

- **Savior Heat and Snow Deer Heated Gear** (`savior-heat`): heat levels, temperature, off
  timer, power off, battery and status. Not tried on a Savior or Snow Deer product.

- **Macna Heated Motorcycle Gear** (`macna-heated-gear`): four heat levels, off timer, power,
  battery and status. It shares its UUIDs with Savior Heat, but Savior's power-off frame turns
  Macna gear on. Not tried on a Macna product.

- **Furygan Fury Heat System Gloves** (`furygan-heat-system`): the opening exchange, heat levels
  with Boost, preheating, status and battery. Not tried on a Furygan glove.

- **Dr.warm Heated Gear** (`dr-warm-heated-gear`): off, temperature, battery and status for
  heated insoles, socks and clothing. Not tried on a Dr.warm product.

- **Thermrup Smart Heat Duo Insoles** (`thermrup-smart-heat`): on, off, temperature from 40 to
  65 °C, battery and status, and how the app keeps a pair in step. Not tried on a Thermrup
  insole.

- **A&D UA-651BLE blood pressure monitor** (`and-ua-651ble`): pairing order, clock, and stored
  readings with pulse and time over the standard Bluetooth service. Not tried on a UA-651BLE.

- **greenTEG CORE body temperature sensor** (`greenteg-core`): core and skin temperature, heart
  rate, heat strain and reading quality from the vendor's published service, plus the
  temperature in its broadcast. Not tried on a CORE.

- **Favero Assioma pedals** (`favero-assioma`): power, balance and cadence over the standard
  Cycling Power service. Calibration and crank length are left to the Favero app. Not tried on
  an Assioma.

- **OpenBCI Ganglion** (`openbci-ganglion`): start and stop, both packet formats (firmware 2 and
  3), contact test and scaling. Not tried on a Ganglion.

- **Rapsodo MLM2PRO golf launch monitor** (`rapsodo-mlm2pro`): battery, versions and warnings
  without a login, and the layout of a shot. Rapsodo's own keys are left out, so shots need
  access from Rapsodo. Not tried on an MLM2PRO.

- **Shearwater dive computers** (`shearwater-dive-computers`): model, serial number, firmware
  and dive log download. Clock and firmware writes are left out. Not tried on a Shearwater.

- **SOOIL Dana insulin pumps** (`sooil-dana-insulin-pumps`): how to recognise one and leave it
  alone. Commands, keys and pairing secrets are left out on purpose; use AndroidAPS. Not tried
  on a Dana pump.

- **BACtrack C6, C8, Mobile and Vio breathalyzers** (`bactrack-breathalyzers`): start a test,
  follow the countdown, read the result, errors and battery. Never a guide to whether you can
  drive. Not tried on a BACtrack.

- **Zephyr BioHarness 3 and HxM BT chest straps** (`zephyr-bioharness`): frame and check byte,
  heart rate, speed, breathing, skin temperature and posture, and the raw signals. Not tried on
  a Zephyr.

- **GME XRS Connect UHF CB radios** (`gme-xrs-connect`): channel, zone, volume, squelch,
  scanning and status over Bluetooth, from the maker's published AT commands. The commands that
  transmit are left out, and the Bluetooth service is not published. Not tried on a GME.

- **CTEK CS ONE battery charger (Gen 2)** (`ctek-cs-one-gen2`): battery voltage, current,
  temperature, charge level and time left. Read-only, from an open-source gateway. Not tried on
  a CTEK.

- **Tohnichi CEM3-G-BT torque wrench** (`tohnichi-cem3-g-bt`): torque, angle and pass or fail
  for each tightening, plus unit, limits and ID, from the maker's manual. Not tried on a
  Tohnichi.

- **RADEX RD1212-BT Geiger counter** (`radex-rd1212-bt`): the dose rate, up to 2.55 µSv/h.
  Higher readings are not worked out, so it is not for safety use. Not tried on a RADEX.

- **Casella dBadge2 noise dosimeter** (`casella-dbadge2`): levels, dose, run time and battery
  from the broadcast, and live readings, start, pause and stop over a connection. Not tried on a
  Casella.

- **Tanita body composition monitors (My TANITA)** (`tanita-mytanita-body-composition`): start a
  measurement and collect stored weight, fat, muscle, water and more. Saving a profile is left
  out. Not tried on a Tanita.

- **SKF QuickCollect vibration sensor (CMDT 391)** (`skf-quickcollect-cmdt-391`): velocity,
  enveloped acceleration, temperature, waveforms and battery. Not tried on an SKF.

- **SOLA GO! smart digital level** (`sola-go-smart`): the angle as it moves, and commands for
  unit, hold, relative angle, beeper and auto power off. Not tried on a SOLA.

- **Hanna HALO2 pH tester** (`hanna-halo2`): pH, millivolts, temperature, status and battery as
  text. Calibration commands are left out. Not tried on a Hanna.

- **Honeywell BW Solo gas detector** (`honeywell-bw-solo`): gas reading, alarm, unit and
  battery. Reads only, and never a substitute for the detector's own alarm. Not tried on a BW
  Solo.

- **Nix Mini 2 and Pro 2 color sensors** (`nix-mini-2-pro-2`): lamp, raw scans, the formula to
  turn them into XYZ, and battery. Not tried on a Nix.

- **Testo Smart Probes (405i, 549i)** (`testo-smart-probes`): air speed, temperature, pressure
  and battery, from two open-source programs. The other probes are not confirmed. Not tried on a
  Testo.

- **Cassia Bluetooth gateways (E1000, X1000, X2000, S2000)** (`cassia-bluetooth-gateways`):
  scan, connect, read, write and listen to Bluetooth devices over the LAN with HTTP, from the
  maker's API guide. Not tried on a Cassia.

- **Shokz OpenRun Pro 2 and OpenSwim Pro** (`shokz-headphones`): battery level, equalizer,
  language and playback over the headphones' control channel. From Gadgetbridge. Not tried on
  Shokz headphones.

- **Godox UL60Bi Lite video light** (`godox-ul60bi-lite`): the vendor message for on, off,
  brightness and colour temperature over standard Bluetooth Mesh. Identify-only for now. Not
  tried on a Godox.

- **SpeedyBee flight controllers** (`speedybee-flight-controllers`): the Bluetooth unlock, and
  reading the firmware name and battery. Nothing that starts a motor is listed. Identify-only.
  Not tried on a SpeedyBee.

- **BBC micro:bit V1 and V2** (`bbc-microbit`): motion, compass, buttons, temperature, display,
  events and UART from the official profile, with the UART directions corrected. Not tried on a
  micro:bit.

- **Nordic Thingy:52 sensor kit** (`nordic-thingy52`): climate, air quality, motion, light and
  sounds, from Nordic's own documentation and firmware. Not tried on a Thingy:52.

- **Adafruit Bluefruit LE modules and boards** (`adafruit-bluefruit-le`): the UART service and
  the controller packets for buttons, colours and phone sensors. Not tried on a Bluefruit.

- **Arduino Nano 33 BLE Sense with the Science Journal firmware** (`arduino-nano-ble-sense`):
  motion, climate, light, proximity and sound readings. Not tried on an Arduino board.

- **Epson LabelWorks LW-600P label printer** (`epson-labelworks-lw600p`): status, tape width,
  feed, cut and printing, from open-source drivers. Epson's app is no longer in the Play Store.
  Not tried on an LW-600P.

- **Zebra ZQ510, ZQ511, ZQ520 and ZQ521 printers** (`zebra-zq5-mobile-printers`): Zebra's
  Bluetooth LE service for ZPL and CPCL, with identity and status requests. Identify-only. Not
  tried on a Zebra.

- **OM SYSTEM and Olympus cameras** (`om-system-cameras`): wake the camera and start its Wi-Fi
  over Bluetooth, then list and download pictures over HTTP. Identify-only. Not tried on an OM
  SYSTEM camera.

- **Dual XGPS150A and XGPS160 GPS receivers** (`dual-xgps-receivers`): position as standard NMEA
  text, plus battery and settings messages, from Dual's own SDKs. Not tried on a Dual receiver.

- **BLE-MIDI reference** (`ble-midi`): the standard for notes over Bluetooth. Covers CME WIDI
  adapters, KORG nanoKEY Studio, nanoKONTROL Studio and microKEY Air, and Roland GO:PIANO88. Not
  tried on a MIDI product.

- **Bluetooth leads** (`docs/research/bluetooth-leads-2026-12.md`): 105 more products that use
  Bluetooth but whose protocol we do not have.

- **Teltonika EYE Sensor** (`teltonika-eye-sensor`): temperature, humidity, movement, tilt,
  magnet and battery from its broadcast. From the vendor's documentation. Not tried on an EYE
  Sensor.

- **RainPoint HCS048B water flow meter** (`rainpoint-hcs048b`): last run, today and lifetime
  totals and low battery from its broadcast. Not tried on a meter.

- **Powerpal energy monitor** (`powerpal`): pulse counts and battery without the vendor's app
  or cloud, once it has been set up. Not tried on a Powerpal.

- **Brava oven** (`brava-oven`): corrects the claim that it has no Bluetooth. Newer ovens pair
  with a wireless probe, but there is still no known way to control one locally. Adds where the
  software versions and recipes are published, and what works without the cloud.

- **Ember mugs: how to claim and pair** (`ember-mug`): the claim key is computed from the
  mug's BLE address, checked against our Mug 2 capture. Pairing is now marked as required,
  because an unpaired device cannot reconnect outside pairing mode. Also adds the Mug 3's
  shorter factory reset and removes one unit's key from the notes.

- **Gerbing Thermogauge tested on hardware** (`gerbing-thermogauge`): heat levels, battery
  notifications and use without pairing are confirmed on a 7 V controller. It keeps its heat
  level when the Bluetooth link drops, so clients have to turn it off first. The device type
  byte does not reliably say how many outputs there are.

- **Parrot Zik firmware is still downloadable** (`parrot-zik`): direct links, sizes and hashes
  for the last Zik 2 and Zik 3 versions, and how an upload resumes.

- **Firmware update protocols** for Nautilus and Schwinn consoles
  (`nautilus-schwinn-consoles`) and Echelon machines with a FreqChip radio
  (`echelon-connect`). From the vendors' apps; not tried.

- **Roomba Max 705 Vac** (`irobot-roomba-v4`): local control over MQTT, its factory reset and
  its firmware signature check. The 104, 105, 205 and Combo 405 still have no known local
  control. From public research and the vendor's files; not tried on a robot.

- **`local_access.internet_block_safe`**: set to `false` when only some models in a spec work
  without the cloud. The router helper then does not suggest blocking the device.

- **Wemo**: Switch F7C027 as its own device, coffee maker modes, the appliance attribute
  format, and joining Wi-Fi on Outdoor Plugs that take no channel. Corrects the model numbers
  of the Motion sensor (F7C028) and Link (F7C031), and the Crock-Pot's second control URL.

- **Huepar S60-BT laser distance meters** (`huepar-s60-bt`): measure, continuous mode, units,
  reference point, angle and stored readings. From the vendor's app; not tried on a meter.

- **UNI-T environmental meters** (`uni-t-environmental-meters`): readings and buttons of the
  UT333BT, UT353BT, UT363BT and UT383BT, and the reading layouts of the UT325F and UT372D.
  Not tried on a meter.

- **Tramex data loggers and moisture meters** (`tramex-moisture-meters`): broadcast readings,
  and starting, stopping and downloading a logger. Not tried on a Tramex.

- **Hioki instruments with the Z3210 adapter** (`hioki-z3210-instruments`): the text commands
  for identity and readings. Not tried on a Hioki.

- **Pantelligent**: temperature and battery are unsigned, as the vendor's app reads them.

- **OWON Bluetooth multimeters** (`owon-bluetooth-multimeter`): live readings from the B35,
  B41T, CM2100B and OW18E, and the B35 family's buttons. From open-source clients. The
  decimal point moves between readings, so digits and decimal places are separate fields.
  Not tried on a meter.

- **Skywatch BL weather stations** (`skywatch-bl`): wind, temperature, humidity, pressure,
  UV and battery, the owner's corrections and compass calibration. Not tried on a Skywatch.

- **Atlas wristband** (`atlas-wristband`): find by vibration, battery, firmware version,
  clock and restart. Workout transfer is outlined only. Not tried on a wristband.

- **Pacif-i, Nissan Leaf, Matic, Ember, Echelon**: Pacif-i versions are named by their data
  (`a0`, `5a`), since nothing ties either to 2017. The Leaf's 2013-2017 state of charge
  position now comes from Leaf Spy instead of an assumption. Matic tokens have an optional name field. Ember clients
  are warned not to read the mug's key automatically. Echelon's own app agrees on the
  Bluetooth identifiers.

- **Pantelligent smart frying pan** (`pantelligent`): pan temperature and battery, from
  the vendor's app. Not tried on a pan.

- **Revogi Delite Bluetooth lights** (`revogi-delite`): power, common colours, effects
  and state for the LTB bulbs, strips and candle. Not tried on a light.

- **Senic Nuimo controller** (`senic-nuimo`): every input, the LED display and battery,
  from Senic's own SDKs. Not tried on a Nuimo.

- **Nautilus and Schwinn consoles** (`nautilus-schwinn-consoles`): live data from the
  Schwinn 170/270 and older Nautilus machines. Read-only, not tried on a machine.

- **Pacif-i smart pacifier** (`pacifi-smart-pacifier`): both versions' temperature
  broadcasts and the second version's start and stop commands, with a warning that it is not
  a medical device. Not tried on a Pacif-i.

- **Twinkly** (`twinkly-lights`): Wi-Fi setup over Bluetooth for Generation II.

- **Keiser M Series bikes and ellipticals** (`keiser-m-series`): cadence, power, heart
  rate, distance and gear from the bike's Bluetooth broadcast. From Keiser's own
  documentation; not tried on a bike.

- **PetSafe SMART DOG Trainer** (`petsafe-smart-dog-trainer`): tone, vibration, static
  levels, PIN setup and reset, and battery. Read from the vendor app, not tried on a
  collar.

- **Neurio W1-HEM setup without the withdrawn app** (`neurio-w1-hem`): the sensor's
  setup address, its Wi-Fi scan and join requests, and the wiring settings. Not tried on
  a sensor.

- **Instant Pot Smart Bluetooth** (`instant-pot-smart-bluetooth`): slow cook, delayed
  start, clock and timer settings, lifetime totals, history requests and fault codes.

- **Flowtoys** (`flowtoys-props`): pattern, colour, wake and power-off packets for the
  bridge Flowtoys sells, and the commands of community bridge firmware 2.0.0.

- **RaceChrono DIY GPS and CAN devices** (`racechrono-ble-diy`): home-built boxes that
  follow RaceChrono's public Bluetooth API. Covers position, speed, altitude, raw CAN
  messages and the CAN filter. Not tried on hardware.

- **Groups, scenes and schedules** for Bluetooth Mesh lights (`bluetooth-mesh-light`).

- **A170 pill box, now tried on hardware and fully working** (`quin-pillcalendar`): the
  clock, alarm, ring and battery commands are confirmed. Also a one-step daily
  alarm command, which weekday each repeat bit means, factory resets for the A170 and
  A1310, how an alarm ends at the box, a machine-readable guide to building an alarm
  editor, and the services the A170 lists over BLE.

- **Quin / Daviky A-1281 pill dispenser** (`quin-a1281`): clock, ring, volume and all six
  alarms. Read from the vendor app, not tried on a dispenser.

- **DENALI CANsmart / HEX ezCAN** (`denali-cansmart`): reading voltages, currents,
  temperature and identity from these motorcycle controllers over USB. Also switching
  circuits by hand, electronic fuse limits, what each circuit does and light
  brightness, with rule numbers for each bike. No write has been tried on hardware.

- **Radtel RT-950 Pro** (`radtel-rt-950-pro`): reading channels and settings over the
  programming cable. Writing is left out, because it can reach calibration data on
  older units.

- **Three devices reached by cable**: the WaterRower S4/S5 monitor's USB port
  (`waterrower-s4-s5`), the original Peloton Bike's sensor cable
  (`peloton-bike-pl01`) and the Sensel Morph (`sensel-morph`).

- **AdMore's USB console** for older light bars, and **VESC requests for chosen
  values** instead of the whole telemetry block.

- **`router_setup.py`: decide what each device on your network can reach.** It
  finds your devices with the specs' own discovery methods and the names your
  router's DNS gives out, and with a login, from the router's lease list. Then it
  asks about each one: block its internet access, block only its updates, filter
  its ads, give it another DNS server, only fix its address, or leave it alone.
  It writes the static leases, firewall rules and DNS settings for OpenWrt and
  MikroTik, applies them over SSH after a yes, and takes them out again with
  `undo`. For a Pi-hole or another dnsmasq box it writes a file to install by
  hand. Rules go by MAC address, so they cover IPv6. Tested on OpenWrt 22.03,
  24.10 and 25.12 and RouterOS 7.25 in virtual machines, not on real hardware.
  Guide: `docs/router-setup.md`.

- **`router_setup.py irobot`: ask your iRobot account which robots you have.** It
  signs in once and saves each robot's name, model, BLID and local password. `scan`
  and `setup` then call your robots by name, and don't suggest blocking one that
  can't do without iRobot's cloud. A robot that is awake says its model itself, so
  that part works without the account too. `scripts/_token_flow.py` makes the calls
  from the spec's `token_flow`. Tried on made-up replies, not yet with a real
  account.

- **`scripts/install.sh`** puts the Python packages the scripts use into `.venv`,
  so that nothing else on the computer changes.

- **`dhcp_hostnames`: recognise a device that is asleep.** The name a device
  gives when it asks for an address (schema P25). A docked Roomba answers no
  probe, but the router still has its lease under `Roomba-…`. Eight specs state
  it: irobot-roomba, magic-home-zengge-wifi, rachio-controller, reolink-camera,
  roborock-local, twinkly-lights, wiz-wifi-light and yeelight-wifi.

- **An `ads` blocklist profile.** The published lists gain one for the
  `advertising` and `telemetry` names a device's firmware contacts. Only LG's
  webOS spec records any so far, so only its list and the combined one exist.

- **Bluetooth Mesh lights, any brand** (`bluetooth-mesh-light`): one spec for every
  light on the Bluetooth SIG Mesh standard, covering setup, encryption, on/off,
  brightness, colour temperature and colour. Packets are checked against the
  standard's own samples. A client needs mesh support to use it.

- **Philips Hue lights over Bluetooth** (`philips-hue-bluetooth`): bulbs that need
  no bridge, with power, brightness, colour temperature, colour, fades and
  effects. Until now one was listed as an unknown device.

- **Three devices from the December research**: Bosch GLM laser distance meters
  (`bosch-glm-rangefinder`, with a checksum no source had written down), the Leica
  DISTO D1 and D110 (`leica-disto-d1`), and the Amazon Cloud Cam
  (`amazon-cloud-cam`), which can be recognised and set up but gives no video.

- **The Govee H5108**, the sensor in the GoveeLife R1 refrigerator thermometer, is
  decoded with the other Govee thermometers.

- **Notes on Sengled's Zigbee, Bluetooth Mesh and Matter lights**, firmware for the
  Sengled G4 hub, the Chef iQ registration requests, Synology's local login, and
  who can reach a Vector robot's wire-pod server.

- **The A170 pill box spec now walks a client through a whole session**: connect,
  read, set the clock, what to show, and test bytes for split replies. It also
  says why a BLE connection shows nothing.

- **Specs can say what breaks a tie between two matches** (P24). `service_data`
  names a service-data UUID, with or without the bytes to expect: Xiaomi product
  IDs, Withings models and Crownstone frames are strict; BTHome, SwitchBot,
  Qingping and others are loose. ATC-flashed thermometers are known by the
  address prefix in their own broadcasts. `local_name_advisory` marks ten whose
  owner can rename them, so a different name no longer counts against them.

- **Specs can say what keeps a BLE link open.** Top-level `keep_alive` (P22)
  names a command to send on a timer, or in answer to a notification. The JLX
  laser meter, which hangs up after about 44 s if its keep-alives go unanswered,
  is the first user, with Acaia scales, Even G1, MYVU, SmartRow, four Govee
  lights, Furby Connect, LEGO SMART Play, the Kano wand, Marstek
  batteries and SmartDawn lights. SOMA V2, QuietCool and the Wyze Lock Bolt now
  say how soon they drop an idle link.

- **A command can say its body is plain JSON.** `body_encoding: "json"` means the
  body is one JSON document and the whole datagram or MQTT payload. Every Sengled
  and WiZ command says so now. Before, a client had to work it out from the spec
  naming no handler.

- **Facts the mobile app had to work out from prose are now data.** New schema
  keys (P21): `body_encoding`, `returns_from`, `is_on_any`, `probe_template`,
  `delimited` probe replies, Wi-Fi setup `role`s, `encryption.padding`, `retry`,
  two `print_geometry` keys and four `framing.scheme` names. With them, Magic
  Home and SP108E state is laid out byte by byte, LOY SPACE panels have separate
  on and off commands, and iPixel, SPOTLED, Even G1, P-touch Cube, Wyze Mesh and
  both Casambi specs name the handler they need. Casambi networks can be told
  apart in a scan. `scripts/test_consumer_stated_facts.py` builds the packets and
  reads the replies from the YAML alone.

- **Lenz heated-wear battery packs (`lenz-heat-battery`).** Socks, gloves,
  vests and insoles powered by rcB 1200, 1400, 1800 and 2000 packs: a
  nine-field ASCII control record, a polled status string, the older
  three-field generation, and the manual's pairing-mode sequence. From static
  analysis; nobody here has driven a pack. Gerbing and HOTWIRED also gain a
  docs page each.

- **Two guides for radio owners: custom firmware, and MARS/CAP mods.**
  `docs/custom-firmware.md` lists firmware people can load themselves, radios
  first and then the rest of the house, with the exact hardware each build is
  for, whether there is a way back, and what it does to the transmit limits.
  `docs/mars-cap-mods.md` covers extended-transmit mods and software unlocks
  radio by radio, says how far to trust each report, and sets out what a real
  emergency changes under the US amateur rules. This project has tried none of
  it on hardware, and both pages say so.
  `scripts/test_radio_transmit_warnings.py` holds one emergency and MARS/CAP
  warning to the same words on every page that describes a transmit unlock, and
  fails if a section of unlock steps has no warning box above it.

- **`token_flow`: a cloud-account login written so a client can execute it.**
  A new optional block on a `cloud_account` setup method (schema P18) turns the
  prose `steps` of an account-token route into an ordered, runnable sequence:
  person-supplied `inputs` (passwords marked `secret`, never stored), optional
  named `handshakes` (an `ecdh_seal` for sealing a password), `requests` with
  `method`/`path`/`host`/`headers`/`body`/`captures` and explicit
  `success`/`outcomes`, and a `result` that maps the credential-bearing reply to
  per-device credentials (a map keyed by id, a list, or a single device). The
  `source:` vocabulary extends P12's (`input:`/`capture:`/`literal:`/
  `handshake:` alongside `credential:`), and `issues_credentials` gained an
  optional `request` key naming which flow request carries each value. Applied
  to **irobot-roomba** (Gigya assertion → iRobot API `robots` map) and
  **eufymake-e1** (ECDH-sealed password → device list → per-device DSK fetch).
  `scripts/test_token_flow.py` drives both flows from the YAML against canned
  replies. Documented in the spec-format guide and spec-evolution P18.

- **`role`: which decoded fields are not readings.** A `format` lays out a whole
  frame, so opcodes, checksums and session nonces are decoded beside the
  temperature, and a consumer that forwards what it decodes had only the name to
  go by. A field can now say that it is `framing`, `key_material`, `identity` or
  `timestamp` (schema P19). One that says nothing is a reading, as before. 84
  specs state it, on 526 of the catalogue's 1,674 decoded fields. Tests keep
  entities off `framing` and `key_material`, and require a role on a field named
  for the packet, such as `checksum` or `reserved`.

- **`no_reading`: when a decoded field holds nothing.** An Airthings Wave 2 fills
  the CO₂ sensor it does not have with 0xFFFF, and a consumer going by the spec
  showed 65535 ppm. An integer field can now list the raw `values` and the flag
  `bits` that mean there is no reading, each with a short reason to show instead
  (schema P20). 15 specs state it where their own notes already said so:
  acinfinity-uis-controller, airthings-wave-family, aranet4,
  blueriiot-blue-connect, brother-ptouch-cube, concept2-pm5, echelon-connect,
  eurotronic-comet-blue, ibbq-meat-thermo, inkbird-ibs-th, openscale-body-scales,
  oral-b-io-smartbrush, weber-igrill, xiaomi-mi-scale and yunmai-scales. Tests
  check that what a field lists can occur in it and has no other meaning.

- **Switches say whether they are the device's own power.** A consumer that
  turns off a group could not tell a receiver's Power from its Mute. `key: power`
  is now documented for any device's own on/off, not only a remote's, and eleven
  more switches carry it: denon-avr-s720w, ember-mug (its heating, which has an
  off and no on), frontier-silicon-fsapi, iledcolor-led-panel,
  ipixel-color-led-panel, led-helmet-display, meural-canvas, rabbit-air-purifier,
  smarter-ikettle, wemo-devices (the slow cooker) and yogasleep-dohm-connect.
  Eighteen that feed something else gained `device_class: outlet`:
  acinfinity-uis-controller (eight outlets), bluetti-power-station (AC and DC),
  govee-h5080-plug, homewizard-energy-socket, ikea-tradfri-gateway,
  meross-wifi-appliances, sonoff-ewelink-lan (three) and tplink-tapo-klap. A test
  holds switches named for power, an outlet, an output, a plug or a relay to one
  mark or the other.

### Changed

- **Withings scales, checked against the other public projects.** The Body Smart / Body Comp and
  Body WBS06 specs were written from one integration. Four more projects were read and the specs
  now say where they agree, add to it or contradict it. Both are still untested here.
  - The specs no longer list writes as prohibited. They document the ones the public work
    describes (set the clock, delete stored weigh-ins, Wi-Fi off, restore the association key,
    write the user list, close a setup session) with who saw each work on which model, and flag
    the ones that can lose data or lock a reader out.
  - Body Smart's Bluetooth address is reported to change on reboot, so identity is now the MAC in
    its advertised service UUID.
  - Wi-Fi mode with a bond is reported to work on one Body Smart; Bluetooth mode is no longer
    described as required.
  - Measurement types 177, 178, 189, 201-203 and 207 have a reported meaning (impedance and a
    status word). They stay unpublished.
  - Error -6, the probe reply layout, the two count bytes in the measurement metadata, the scale's
    unset clock, and what stops the key lookup (no password login, two-factor on).
  - WBS06 has a BLE service at model group 0007 and two known stock firmware versions.
  - New page: [Withings scales: who has worked out what](docs/research/withings-wpp-landscape.md),
    with Body+ (WBS05) as the next candidate.

- **Scripts and tests load specs through one module**, `scripts/_specs.py`, in place of about
  twenty copies. It uses the C YAML parser, so `validate_specs.py` takes 4 seconds, not 14, and
  it rejects a key written twice in one mapping, which PyYAML silently resolves to the last one.

- **`GAPS.md` no longer carries a spec count.** Nearly every spec PR had to edit that line.

- **The APK monitor writes candidate specs under `workspace/`**, not inside the validated
  `device-specs/` tree. It refuses to merge a spec that is invalid, that already exists, or that
  a reviewer did not pass on clean-room compliance.

- **`advanced` now means the result would surprise you.** About 190 commands lose
  the flag, because what they do is clear from the name: setting a temperature,
  heated clothing, plugs, sprinklers, reboots, lighting a grill, opening a garage
  door or a lock, starting a mower. Their warnings move to `notes`, now a declared
  key on BLE commands. Clients put no advanced command behind a control, so these
  can have their sliders and switches back. It stays on firmware writes, resets,
  permanent erasure, limits nobody can see (house wiring, motor current), and
  commands that do something other than they say. 24 specs also stop asking for an
  "I understand" before showing their controls; the warning stays as a banner. The
  policy is in `docs/CLEANROOM_RULES.md`.

- **How to find a Roomba.** Its spec now says which mDNS type a robot announces
  (`_amzn-alexa._tcp`, shared, so go by the name in front of it), to ask a known
  address directly as well as by broadcast, and that iRobot's app reaches a
  docked robot through the cloud. A 2025 model can answer the discovery and still
  have no local control.

- **Which Roombas need iRobot's cloud.** Both Roomba specs now list their models by
  the start of iRobot's model number. No robot of the 2025 line has local control to
  rely on, not just the 105, 205 and 405. The Combo Essential does, and moved to the
  local spec. Two robots are sold as Roomba 675, one of each kind.

- **iRobot sign-in errors.** A locked account is no longer called a wrong password,
  and the API host is the one iRobot's directory gives now (`unauth3`).

- **`literal:` in a `token_flow` JSON body** is sent as the value it reads as, so
  `literal:0` is a number. The schema and the guide say so now.

- **Where a 2025 Roomba's cloud tokens are** is in the spec as paths that a program can
  follow. It was a sentence before. A credential can now have four more fields. `id_field`
  is for a list entry that serves several devices, `reply_path_fallback` for a reply that
  comes in more than one shape, `bundle` for values that only work together, and `id_claim`
  for a token that lists its devices. The validator refuses a `reply_path` that isn't a
  path. The V4 spec also no longer says to pick a token by its deployment, which a token
  doesn't name.

- **The topic prefix and broker of a 2025 Roomba** come from the robot's own deployment.
  The spec took the one that is current for the account, and a robot on another one
  acknowledges commands and ignores them.

- **The tests moved from `scripts/` to `tests/`**, with their fixtures. `pytest`
  finds them as before. Entries from before the move give the old path.

### Fixed

- **Re-verified the research-archive specs against their primary sources and corrected them.**
  About a quarter carried at least one fact that would have broken a client built from them --- a
  library UUID taken for the device's own, a sibling product's identifier, an offset off by one, a
  command from the wrong table, or one transport claimed for every model. Corrections to specs
  already published include `super73-ebike` (identification and firmware-update services
  relabelled), `pure-electric-scooter` (status header byte), `ifit-fitpro` (package name and unlock
  transform), and the restoration of facts earlier drafts had deliberately omitted against the
  clean-room rules (`rain-bird`, `urtopia-ebike`, `worx-landroid`, `microsoft-band`,
  `sleep-number-sleepiq` and others). Corrected, already-published specs:
  `aiper-pool-robot`, `air-mentor-pro`, `aura-digital-frame`, `beyond-power-voltra`,
  `cielo-mrcool-smarthvac`, `colmi-yawell-rings`, `daly-bms`, `euc-wheellog-ble`, `gecko-spa`,
  `ifit-fitpro`, `ipixel-color-led-panel`, `jbd-xiaoxiang-bms-ble`, `linak-idasen`,
  `logitech-harmony-hub`, `microsoft-band`, `novatek-dashcam`, `owlet-smart-sock-2`,
  `parrot-minidrones`, `pure-electric-scooter`, `rain-bird`, `renpho-r-q002-n`,
  `roca-inwash-toilet`, `samsung-galaxy-ring`, `sleep-number-sleepiq`, `sony-headphones-mdr`,
  `super73-ebike`, `uplift-desk-ble`, `urtopia-ebike`, `veryfit-2-fitness-band`, `worx-landroid`,
  `xiaomi-huami-miband`, `yi-home-camera`, `zendure-solarflow`, `zwift-controllers`.

- **UREVO walking pads can be started.** The field called a workout mode is a target step count, and
  the app's plain start leaves all four targets at 0, so the command needs no input. It now has a Start
  button. Speed is in tenths of the unit the pad is set to, km/h or mph, so the speed control names no
  unit and stays within 1.0 to 4.0. Also added: the status report and speed-range layouts. Read from
  the app, not tried on hardware.

- **Beurer BM92 readings were described with the wrong byte order**
  (`beurer-series800-blood-pressure`). The record is little-endian, and the status byte is at 17, not
  18. A client built from the old version reads the pressures wrongly. The clock-write command is
  removed because the vendor app never sends it to this model, and the spec no longer says that app
  asks for a bond. "Series 800" is the BM69W, not the BM92; the spec's file name stays the same.

- **About 230 device specs checked again against their research.** Each proposed change was checked
  by a second reader against the source, and the result was reviewed once more. Nearly all of it
  comes from vendor apps, manuals and public clients; no device was driven for this change. If you
  built a client from an older version, these are the ones that would have failed or done harm:
  - AM43 blind motors (`am43-blind-motor`): the command called "reset limits" is really a factory
    reset. It is renamed, and setting the travel limits over Bluetooth is now documented.
  - Schlage locks (`schlage-smart-locks`): one history download size could have written to the
    factory-reset attribute. The timezone, user ID and firmware-update details are also corrected.
  - Rabbit Air (`rabbit-air-purifier`): the Wi-Fi module versions that accept a control key were
    swapped. Each model now has its own setup and reset steps.
  - Tapo and Kasa KLAP (`tplink-tapo-klap`): the starting sequence number and its test vectors.
  - Apple AirPort (`apple-airport-acp`): the login session key is 40 bytes, not 20.
  - Omron (`omron-connect`): the sending and receiving channels were the wrong way round.
  - Insta360 (`insta360-camera`): "authorized" and "refused" were the wrong way round. The Wi-Fi
    HTTP control is added.
  - Nuki (`nuki-smart-lock`): the pairing steps, and a paperclip reset that was wrong.
  - June oven (`june-oven`): the pairing PIN, and why the oven rejects a replacement server.
  - Victron (`victron-instant-readout-ble`): how a missing current reading is recognised. Ten more
    product types are added.
  - OBDLink MX+ (`obdlink-mx-plus`): it is a Bluetooth Classic adapter.
  - Also corrected: Lightify gateway, Parrot drones, SwitchBot, UREVO walking pads, VanMoof,
    Fingerbot and BowFlex 560.
- **Some commands have new names, because the old ones were wrong.** Clients that look them up by
  name need updating: `am43-blind-motor`, `astral-hoops`, `chemion-glasses`, `magic-display`,
  `schlage-smart-locks`, `seeblue-motorcycle-led` and `urevo-walking-pad`. On Chemion, `play_slot`
  is now a different message.
- **`dyson_discover.py` reports the real serial.** It used the hostname; the serial is in the
  service name.

- **Wire format corrections from the mobile app's list.** All of these come from reading vendor apps
  and public clients; none was tried on hardware for this change.
  - SEEBlue (`seeblue-motorcycle-led`): the length byte counts the packet bytes only. The schema said
    it also counted the index and protocol bytes.
  - LED space and Nyan (`led-space`, `nyan-bt-image-controller`): no length goes in front of a frame,
    over Bluetooth or UDP, and nothing is split at 180 bytes.
  - PAX (`pax-vape`): a message is filled to 16 bytes before it is encrypted.
  - SP108E (`led-shop-sp108e`): the Wi-Fi setup frame had its password and token fields mislabelled.
  - WLED (`wled-controller`): Wi-Fi setup now goes through `/json/cfg`. The settings form clears
    every field it is not sent, the setup network's password included.
  - iLEDcolor (`iledcolor-led-panel`): a still picture has a 22-byte item header in both public
    sources. The 20-byte upload we once sent stays as a record only.
  - Matter (`matter-device`): only a fallback, so a speaker or hub that speaks Matter keeps its name.

- **eufyMake E1 / AnkerMake sign-in challenges** (`eufymake-e1`). The captcha image comes in the
  login reply itself, and the path the spec gave for it does not exist. The emailed-code step answers
  code 0, so a client following the spec took it for a finished sign-in. Wrong and expired codes are
  now told apart. `token_flow` gains `inputs[].image`, optional headers and `second_factor_invalid`.
  LAN search now checks the ID, because cameras answer the same probe. Passwords over 20 characters
  are refused. The printer's own command timeouts are listed too.

- **eufyMake E1 / AnkerMake sign-in and discovery** (`eufymake-e1`). Sign-in needs two headers the
  spec did not list, `App_name` and `Model_type`. Without them every sign-in fails with code 10000,
  whatever the password. The LAN search is now exact: port, probe and reply layout, confirmed on a
  real E1, and it needs no account. The printer list uses the real field names (`station_sn`,
  `station_name`) and the `/v1/app` paths.

- **LED panel details that would have broken a client.** iLEDColor's StartStream announces only the
  bytes sent in chunks, not the start and end packets, and EndStream goes to A952. SPOTLED colour
  type 128 is RGB323, not RGB332, and no SPOTLED firmware image was ever obtained. Magic Display
  lights a pixel above 128, not at it, on its larger sizes, and packs `STYPE5X36N` like 12x48.
  iDotMatrix factory reset is now marked advanced. Divoom documents port 9000 for hardware version
  96.

- **The LED sign app survey** listed iLEDColor, LED space and Divoom as not yet mapped.

- **The JSON API build now applies the same checks as the CI gate.** It skipped the one for
  `allowed` values outside an integer type's range.

- **Helper scripts that gave wrong answers without an error.** Among them: a glyph could load
  outside content through a `<style>` element, `check_links.py` called a domain that no longer
  exists "blocked", `run_static_target.sh` tried to run the paths it was printing,
  `fetch_apks_apkeep.sh` dropped its download options under GNU parallel, and `wemo_setup.py`
  rejected the option order in its own examples. The Hue and Roku discovery scripts now fetch a
  description only from the device that replied.

- **Stale docs**: category, setup-type and transport lists that had fallen behind the schema,
  links to paths that do not exist, and the Google Play download command.

- **Instant Pot state was read from the wrong byte** (`instant-pot-smart-bluetooth`). A
  cooker that was off showed as keeping warm. The state now comes from byte 5, and byte 4
  is shown as the program.

- **Flowtoys production bridge had its two main characteristics swapped**
  (`flowtoys-props`): `49550002` sends notifications and `49550003` takes commands. The
  spec also no longer calls UDP 8888 an OSC port.

- **A Govee H5075 is no longer taken for an Apple device.** Its second advertisement is
  an iBeacon, which carries Apple's company ID whoever makes it. The spec now matches
  that beacon exactly.

- **ProGLOW controllers**: the spec now lists the four models by their advertised
  type, gives both published pairing-reset counts (15 touches, or 5 in the 2022
  manuals), and corrects the length of the older time-sync frame to 15 bytes.

- **JBD battery replies pass their checksum.** The spec summed one byte too many,
  so a client following it would have refused every real reply. The vendor's own
  sample replies are now in the spec and the tests.

- **A connected Govee H5075 can show temperature and humidity.** The spec
  described both readings but never said where to read them, so an app following
  it showed nothing. Battery, and readings without connecting, still need app
  support; the broadcast layouts of all 21 models are now data an app can read.

- **Govee thermometer names are matched model by model.** The old pattern also
  took in Govee plugs, meat probes, buttons and leak sensors, and missed the
  `GV5111`, `GV5112`, `GV5129`, `GV5179` and `B5178` names. H5102 and H5103 are added.

- **Brightness on older Govee lights.** The H6101 and H6104 backlights and nine
  other models take 20 to 254, not a percentage, so 100 % came out at about 40 %.
  Models where it depends on the hardware version are listed.

- **Govee H5082 and H5086 plugs get their own on and off commands**, with one
  switch for each H5082 outlet. The hardware version request was missing a byte.

- **The Govee light specs no longer claim the H6001 bulb or the H6101 and H6104
  backlights** under their older names. Those have specs of their own.

- **Fewer devices are taken for something they are not.** AirPods were listed as a
  ProGLOW light controller, because its service number is also a standard
  Bluetooth Classic one. Eleven specs no longer match on a service number that
  many unrelated products share, and go by name instead; the LED name badge now
  needs its name and its service. A Govee thermometer is no longer offered as a
  Govee light, nor a Govee plug as a thermometer. TTLock matches the whole form
  of its name, not just "S2".

- **A pill box is no longer an Inkbird thermometer or an iLEDColor panel.** The
  Quin A170 matched both on a service UUID they share (`ff00`, `af30`), which
  outranked its own name. The new `require_name_and_service` (P23) says a name
  and a UUID are both needed, and both specs now set it. iLEDColor panels also
  match on their manufacturer payload. So do 11 more specs whose name is fixed and
  whose advertisement carries both: Orba 2, Beurer Series 800, the F7 oximeter,
  both cat printers, Concept2 PM5, the JLX meter, Lippert OneControl, Pix,
  Rabbit Air and SmartRow. The cat printer spec now lists every model's name.

- **JLX laser meter: rechecked against the vendor-app capture.** The spec said
  the meter lacks Appearance (0x2a01) and that by-type reads work. It has
  0x2a01 and wrongly denies it, and no by-type read of a value has been seen to
  work. The 0xDB link checksum is a mistake in dead app code, not a firmware
  variant; the first two writes may go in either order; LDM130 claims are marked
  as assumed. The captured frames are now test vectors. The spec also gains the
  connect steps, the reading's layout, bound Distance and Display Unit entities
  and a Measure button, so a client can run the meter from the YAML.
- **Facts that were wrong.** Magic Home controllers do not advertise over mDNS,
  and answer discovery with `ip,mac,module`. LOY SPACE's `power_toggle` sets the
  power and does not flip it. iPixel's panel-size table had one size wrong and
  lacked five. Synology's spec claimed reply fields under names no source gives a
  type for. WLED's Wi-Fi form empties whatever is left out of it, the setup
  network's password included, and the spec now says so.

- **Gerbing Thermogauge no longer claims a Snooz.** The spec matched on service
  UUIDs that were never seen in a Gerbing advertisement, one of which the Snooz
  sound machine does advertise. It now matches by name only. It also gains a
  safety advisory, one-tap Off commands, and the setpoint reading of the heat
  byte. Its heat level stays an ordinary slider.
- **HOTWIRED heated gear covers two more modules.** `BT-1100` and `BT-1212` come
  from the maker's own ADDHEAT app, which drives them with the same frames.

- **Aranet4: the current readings state their scale and unit.** Two fields of
  f0cd3001 had their scale only in their names, `temperature_c_x20` and
  `pressure_hpa_x10`, so a consumer showed 470 for 23.5 °C, and no field had a
  `unit`. Now each reading has its unit and class, and those two their `scale`.
  The scales would have made a calibrating sensor read 819 °C or more, which is
  what `no_reading` on the CO₂, temperature and pressure is for. Found by
  liberatedbread-mobile's December 2026 audit of what it forwards to Home
  Assistant and what its groups switch, like `role`, `no_reading` and the switch
  marks under Added.

- **Baofeng targets: who may widen a transmit range, and which radios can.**
  The UV-5R page said a wider range was legal to configure and unlawful only to
  use. That depends on the radio: a GMRS or FRS radio loses its certification
  when transmit frequencies are added (47 CFR 95.337), and a Part 90 licensee
  may not program frequencies they are not authorised for (47 CFR 90.427(b)).
  It also linked a CHIRP wiki page that no longer exists, and said the maker's
  software writes the band-limit fields, which is disputed. The UV-17Pro page
  said no radio in the family has an adjustable range. The K6 has a selector
  for it, and two other models change range with keys held at switch-on.

- **eufyMake E1: the MQTT key and the DSK are two different keys.** The spec
  (and research note) previously said the per-device **DSK** was the symmetric
  key the MQTT control channel is encrypted under. It is not: the MQTT payload
  key is the per-device **`secret_key`** from `query_fdm_list` (AES-CBC under
  the fixed IV `3DPrintAnkerMake`), and the **`dsk_key`** from `get_dsk_keys` is
  the ThroughTek **P2P login** key. Both are now issued credentials in their own
  right. The account login is corrected to an email + password `POST
  /v2/passport/login` whose password is ECDH-sealed to a fixed app-embedded
  server key — confirmed live to the point of server-side decryption — rather
  than a key-exchange step; the `/v3/pc` `/openapi` key exchange is a separate
  transport-encryption layer that the token grab does not use (confirmed live:
  HTTP 401, not 463). Vendor-app internal method names were scrubbed from the
  research note to roles, per the clean-room rule.

- **iRobot Roomba: password framing, the `delta` topic, and the account
  route.** The password reply's payload opens with the probe's magic echoed
  back (`ef cc 3b 29`) and a status byte, so the password starts at byte 7.
  dorita980's offsets 13 and 9 are that same byte, counted after a UTF-8
  round trip. The old "skip the non-printable run" rule stopped at the
  printable `;)` in the echo and returned it glued to the password. The rule
  now honours the length byte, checks the `0xf0` type byte, and reads the
  unsupported answer from the status byte. `delta` is where a client
  publishes settings, not a state feed (dorita980 `setPreferences`), so the
  readings bind the `#` subscription both reference clients use. The account
  route names where the endpoint directory actually keeps the iRobot API base
  (`deployments[current_deployment].httpBase`) and that the Gigya sign-in
  host is `accounts.` + `datacenter_domain`, both checked against the live
  directory. Mission phase lists `chargingerror`.
- **Consumer-reported spec gaps (liberatedbread-mobile SPECS_TO_FIX, December
  2026).** WLED's entities map state from the root of the reply they poll
  (`is_on: "on"`, `brightness: "bri"`, `value: "live"` / `"uptime"`) instead of
  the `GET /json` envelope, and the schema's `state_mapping` text says which
  root a path is measured from. Credential parameters on Easee Charge Max,
  Meross Wi-Fi appliances, Somfy TaHoma Developer Mode and Sonoff eWeLink LAN
  say where a person finds the value; Meross `owner_config_key` names its
  typed-in key `replacement_account_key` so it no longer collides with the
  stored `account_key` credential. The legacy Mi-Light bridge declares the
  `lan_protocols` token its probe answers are matched by; SenseME states its
  `listen_port`. AUTOBABA's resource chunk count is little-endian as measured
  on hardware. FOREO Peach 2's client read-back instruction moved out of the
  user-facing `advanced_reason`. Shining Glasses no longer claims Magic
  Display's key; the Shining Mask and Glasses docs agree with their YAML on
  colour order and the ANIM/IMAG spellings.
- **Independent review: VanMoof unlock and Withings attribution.** VanMoof
  unlock now follows VanMoofKit's explicit `awaitingUnlock` command `0x02`,
  with bounded polling that accepts transitional 2 but requires eventual 0;
  pymoof's conflicting generic `0x00` setter is documented as unproven rather
  than declared. Withings measurement merging now preserves groups by
  `(time, attributed_user)`, deduplicates types within each group and suppresses
  reread duplicates per user/time/type. Regression vectors cover unlock
  transition/timeout behavior and Bob 90 kg + guest 55 kg + Alice 65 kg at one
  timestamp, all surviving with attribution.
- **November 17 lock/valve independent-review hardening.** Danalock now states
  the exact 13-byte TLS GCM AAD and carries independently recomputed encrypted
  Finished/application-data vectors. LeakSmart recovery advances a fault epoch
  on every failure and rejects stale or pre-clear in-flight reads. FC unlock
  confirms only result 0; 0xF1 remains handshake-only and never triggers replay.
- **Wyze bridge coverage and stream contracts.** The docker-wyze-bridge spec now
  uses only its documented TUTK model allowlist, manual bridge/NVR host
  discovery, lowercase camera slugs, the actual HLS playlist URL, default-on
  `WB_AUTH`/`WB_API` and `STREAM_AUTH` alternatives, and product-scoped reset
  instructions. TUTK P2P/relay/LAN modes and continuing cloud dependence are
  explicit, including that relayed upstream media does not move the local
  bridge endpoints. The stock-firmware no-local-API statement now names the
  narrow legacy RTSP exception instead of overgeneralizing.
- **Sensor, energy, mobility and diagnostic protocol correctness.** Aranet
  Radiation, SensorPush generations, Ruuvi DF3/DF5, b-parasite/BTHome,
  Mopeka and pvvx layouts now use their actual widths, offsets, signedness and
  unavailable sentinels. Tuya BLE v3 has one-byte DP lengths, signed values and
  the local-key/device-random KDF; Zigbee keeps two-byte DP lengths and gains six
  soil_3 fingerprints. Mi Flora clear history requires its two-write sequence.
  Bluetti/JBD no longer cross-identify over their shared endpoint; JBD checksum,
  reassembly and 10/100-unit variants are explicit, and all constant Bluetti
  output commands are advanced. Enphase documents the reviewed password map,
  four-frame SRP and AES-256-CTR without reversing relay directions. Victron
  describes second-block CTR and LSB-first sentinel-before-sign decoding.
  OpenEVSE, Concept2, FTMS, VESC, OBD/ISO-TP/UDS and clean-room labels receive
  corresponding focused corrections. WheelLog's other-brand speed/current/voltage/
  temperature scales and shared FFE0/FFE1 transport are explicit, with manual
  discovery retained. Review follow-ups add Victron's AUX selector and shifted
  non-byte offsets, Mi Flora's acknowledgement gate, Mopeka's configured-MAC-only
  identity, Enphase's phase-4 nonce slices, and JBD's operation-status offset.
  Two standard-library modules carry 21 independent fixture and regression
  checks; verification levels are unchanged.
- **Lighting and health protocol audit corrections.** ELK-BLEDOM effect and
  microphone frames, LOY BLE length-prefix boundaries and subscriptions,
  Twinkly RGB/effect/realtime/provisioning behavior, WLED segment-zero color
  and info fields, and SPOTLED's captured Version/BufferSize vectors are now
  implementable. Also corrects iLEDColor display power, Aurora power roles,
  Seeblue matching/subscription, XKGlow readback, ProGLOW password width,
  Govee H6001 BLE-only scope, and Magic Display's phantom multi-frame command.
  Chef iQ, INKBIRD, iKettle, Hyperice, Silk'n, Oral-B, openScale, Etekcity
  ESN00 and Mi Scale layouts/discovery receive corresponding corrections.
  New independent standard-library vectors cover every meaningful codec and
  frame change. Source-derived findings stay reported/untested; existing
  capture-confirmed SPOTLED, AUTOBABA, iLEDColor and Oral-B work is preserved.
- **Independent review corrections.** LOY's outer length prefix is restored
  except on capture-proven AUTOBABA; Trisa optional fields now compact in flag
  order; Twinkly provisioning declares complete authenticated station bodies
  with the 2.4.23–2.4.29 transition unresolved. ESN00 ITEM_STATE is no longer
  a fault, Beurer's live timestamp flag is masked, Oral-B FF29 is read-only per
  the current capture-tested implementation, and AUTOBABA's source-derived
  feature confidence no longer masks its separate raw-GIF capture evidence.

### Added

- **November 17 LAN appliances: four research-backed protocol specs.** TP-Link
  Tapo/KLAP gains parallel TDP discovery, fixed-seed v1/v2 handshakes and CBC
  sessions, securePassthrough RSA/AES, bounded 403 recovery and a non-executable
  TPAP appendix. Meross plugs/switches and MSG100 gain UDP discovery, signed
  envelopes, Encrypt.Suite and legacy owner-selected Config.Key provisioning.
  Sonoff gains SRV/TXT discovery and separate stock AES envelopes versus the
  Basic R3/RFR3/Mini-only keyless DIY object API. Somfy TaHoma Developer Mode
  gains the official bearer HTTPS setup/devices/states, event-listener and
  execution APIs with Overkiz root/PIN checks. All four remain identify-only
  pending dedicated encrypted/session or bearer/TLS/action/state handlers.
  All four are reported/untested, with
  advanced attended mains/garage/shade writes and 35 independent offline tests.
- **November 17 mobility and scale transports: three bounded protocol specs.**
  VanMoof S3/X3 gains the legacy `6acc55` AES-128-ECB profile with strict fresh
  challenges, authenticated battery/distance/speed/lock reads and attended,
  readback-gated lock/unlock/bell-tone writes only. Withings Body Smart WBS13
  and Body Comp WBS12 gain separate BLE WPP model routes with mutual SHA-1,
  stored-state/all-record reads, exponent scaling and per-user/time/type dedupe;
  `SYNC_OK` remains WBS13-only. Withings Body/Nokia Body WBS06 gains its
  distinct incoming BlueZ RFCOMM listener, FragFsm and weight/time/battery
  scope, with CoreBluetooth and ESPHome BLE proxies explicitly incompatible.
  All three are reported/untested and identify-only pending dedicated session
  handlers. Independent OpenSSL/stdlib vectors cover every codec and lifecycle.
  Other VanMoof models and writes, Withings deletes/association/roster/unit/
  Wi-Fi/firmware operations, WBS06 composition, v551/WBS05S patches and
  YourOwnWeigh replacement services stay excluded. The missing-device and
  keeping-alive claims are narrowed to these actual local paths.
- **November 17 lock and valve protocol research: four new specs and guides.**
  LeakSmart's Zigbee valve gains exact HA On/Off open/close and readback,
  0.1 V battery decoding, obstruction alerts and monthly-cycle suppression.
  Wyze Lock Bolt v1 (WLCKB1 only) gains manual-only NUS transport, ARC-framed
  legacy/ID2 TLVs, marker-validated AES status and a cloud-export boundary;
  ID2 actuation remains unresolved. Danalock V3 gains DMI escaping, reliable
  sequencing, encrypted broadcasts, TLS/AFI session semantics, mandatory
  certificate validation and cached-token offline operation, with BTZE-only
  live-evidence scope and Zigbee/Z-Wave survival notes. FC SmartHome gains
  v1/v2 encrypted frames, identity/session keys, read-only model/user/history
  queries and the corrected advanced unlock opcode. All four include lifecycle
  and remaining-unknown boundaries plus independent standard-library vectors;
  encrypted/session-based entries are identify-only and all actuation stays
  advanced, attended and outside generic one-tap consumers. No hardware was
  driven, and no owner keys, tokens, serials or MACs are included.
- **Two distinct Casambi BLE mesh protocols.** New identify-only,
  reported/untested specs and owner guides separate Evolution network protocols
  10–11 from Classic full-session protocols 5–9. Evolution covers company
  `0x03c3`/FE4D discovery, new session/management/OTA UUIDs, strict 23-byte
  NodeInfo, P-256 ECDH, folded SHA-256 transport keys, directional AES-128-CTR
  nonces/counters, CMAC verification, type-7 targets/opcodes and fixture-driven
  type-6 state. Protocol 12 is explicitly unsupported. Classic covers its
  8/13-byte connection read, visitor four-byte and manager sixteen-byte CMAC
  envelopes, nonzero 16-bit sequence, operation records and plaintext state.
  Legacy framing and the separate direct FE3D API are excluded rather than
  conflated. Both document complete-warm-cache versus first-time cloud
  provisioning, reset/rejoin/foreign-unpair limits and advanced OTA caveats.
  Independent standard-library suites rebuild fresh Evolution NodeInfo, both
  ECDH directions, auth/CTR/CMAC packets, invocation and public-fixture state
  vectors, plus all relevant Classic full-session golden vectors and malformed
  cases. No owner keys, private topology or hardware operations are included;
  bespoke consumers remain necessary for `supported` integration.
- **Two bounded Wyze local-protocol specs.** Bulb Color `WLPA19C`/MeshLight and
  original Light Strip `HL_LSL`/LightStrip gain their encrypted port-88 request
  format, cloud model/type/firmware gates, ordinary attended property writes,
  exact model resets and independent OpenSSL/stdlib vectors using invented
  credentials. HTTP 200 is acknowledgement only: no local state read or generic
  consumer handler is claimed. Legacy official RTSP is restricted to Cam v2
  installed `4.28.4.49`, standalone Cam v3 installed `4.61.0.3` (archive package
  `4.61.0.1`) and Pan v1 installed `4.29.4.49`, with an advanced microSD route,
  rendered feature-loss/AI/Cam Plus/interruption warnings, official archive and
  inner-binary SHA-256 values, and opaque app-generated full URLs rather than
  invented ports or paths. Both remain reported/untested and identify-only.
- **Personal-device crypto sessions: Oura and Nura.** Oura Ring Gen3 and Ring 4
  gain owner-key AES-128-ECB authentication, metadata and strict raw history sync
  with decisecond cursors, capability-selected millisecond bundles,
  summary-required atomic batches, destructive-reset/key-install recovery and an
  advanced DFU-entry-only operation with synthetic result parsing. Firmware image
  transfer, bootloader layout and interrupted-update recovery remain unknown.
  Original Nuraphone firmware 606 gains Classic SPP GAIA framing, direct-J0
  AES-GCM with directional counters, challenge validation, timeout invalidation
  and only its CONFIRMED battery/ANC/immersion/profile/name/personalisation/
  sleep/button/hearing-signature operations plus raw cable/EU reads. Official
  Android offline token/date gates, pre-authentication timestamp and plaintext
  fallback boundaries are documented without enabling profile deletion. Both are
  identify-only and untested here, with advanced attended device writes, explicit
  provisioning boundaries and independent standard-library crypto, framing,
  malformed-input and session-lifecycle vectors. No universal live Oura
  HR/SpO2/RData/scores or Nura tone/fit/destructive/other-model commands are
  claimed. The older Nura note's offline-profile and key-storage claims and the
  missing-device Oura live-HR claim are corrected.
- **November 15 audit follow-up: Anova Mini and Nano protocols.** Separate,
  model-scoped specs and owner guides cover the Mini's JSON/Base64 GATT commands
  and the Nano's distinct COBS/proto2 TX/RX transport, with independent
  standard-library vectors for both. Heater start and setpoint writes are
  `advanced`; stop stays immediately available. Both are source-derived and
  untested: notification/state semantics, safe operating limits, pairing details,
  reset behavior and firmware/bulk operations remain explicit unknowns. Static
  app evidence corroborates only their UUIDs, including the Mini's `96e3` clock
  mapping, not live compatibility or framing.
- **Ninebot Z EUC and reported FIXD transport identities.** The WheelLog spec
  gains read-only Ninebot Z framing, session-key XOR, controller/dual-BMS
  telemetry and independent standard-library codec/reassembly vectors. An
  identity-only research note records FIXD2, legacy/OEM FFF0/FFF1/FFF2
  profiles and legacy Kickstarter SPP outside the executable OBD spec, with
  no inherited setup, reset, commands or diagnostic requests. Both remain
  untested; no Ninebot vehicle writes were added.
- **Replacement-firmware and read-only local protocols.** Three untested specs
  and guides cover Spotify Car Thing running Bridgething (explicitly not stock),
  Nabaztag/tag running ServerlessNabaztag, and direct PicoStill telemetry.
  Bridgething documents Classic RFCOMM, the iAP2 alternative, gateway/webapp
  WebSocket boundaries, DEAD v2 framing, typed envelopes, and a 122-command
  directional catalogue with independent golden-frame tests. Nabaztag covers
  all 34 OpenAPI operations, head-button SoftAP setup, and separate resource,
  weather, NTP, and AI dependencies; relay secrets never reside on the rabbit.
  PicoStill is limited to raw nine-field `GET /data` telemetry with unknown
  units and no actuation or firmware bindings. Bridgething and PicoStill are
  identify-only until bespoke consumers exist; Nabaztag retains supported
  command/entity bindings while exact OpenAPI metadata lives in
  `protocol_details`. Existing PicoBrew research now distinguishes
  appliance-to-replacement-server routes, the no-op `picoChangeState`, and the
  absence of an HTTP emergency stop.
- **Five camera, irrigation and energy protocol specs.** Blackmagic Bluetooth
  cinema cameras gain the vendor CCU/GATT framing and six-digit bonding flow;
  Combustion Probe V1/V2+ gains packed temperature, old/new status,
  prediction/alarm and CRC-checked UART handling; Hunter NODE-BT gains the
  upstream two-station JSON/PIN core with split-array schedule safeguards;
  Easee Charge Max gains an EC-JPAKE/AES-GCM session, schema-less protobuf
  telemetry and bounded non-installer controls; ANT Smart BMS gains separate
  read-only legacy 140-byte and dynamic 2021+ decoders with GATT fallback.
  All five remain untested here and carry independent standard-library
  vectors, explicit reset/rejoin/credential boundaries and documented unknowns.

- **Five research-backed watch, EEG and scale protocols.** PineTime with
  InfiniTime 1.16.0 gains standard battery/HR/DFU, music, navigation, call,
  motion, Simple Weather and BLE FS, with independent role declarations for
  watch-hosted and companion-hosted CTS/ANS. Original NeuroSky MindWave Mobile
  gains a Classic SPP ThinkGear parser (169-byte bound, complement checksum,
  eSense, signed raw EEG and 24-bit band powers), explicitly excluding Mobile 2
  BLE. MyKronoz ZeTime gains fragmented GATT envelopes, serial/info and computed
  timezone sync, with notification/weather/history limits left explicit.
  Bangle.js 1/2 gains NUS Gadgetbridge JSON lines and optional advanced JS,
  HTTP/file/intents/code-upload boundaries. YUNMAI Mini/SE connected and
  X/Mini 2S broadcast variants gain XOR/version/address validation and final
  rearming. All five include lifecycle, pairing/reset/rejoin and source/unknown
  boundaries plus independent standard-library tests; no hardware was driven.
  Independent-review hardening removes generic measurement entities, isolated
  multi-write commands and partial DFU updates: Bangle.js and ZeTime are
  identify-only, YUNMAI keeps only configuration commands generic, and checksum-
  less connected variants stay excluded until captured evidence exists. NUS is
  transport, never Bangle identity: manual model selection and a read-only
  Android Integration `ver.fw`/`ver.hw` check now gate every write.

- **Project July and HomeWizard local APIs.** A separate second-gen June
  Tegra/APX Project July 0.9.1 identify-only spec and guide document native
  local pairing, status/cook/media routes, signed-frame preservation,
  installer-backed CA trust and plan-safe cook protocol for bespoke clients;
  generic signed cook controls are explicitly backlog. Stock June no-local
  claims are now firmware-scoped and cross-linked. New HomeWizard P1 specs cover
  negotiated v1/v2 discovery, exact optional fields and aliases, physical-button
  tokens and CA hostnames; the Energy Socket spec is v1 and GET-only, including
  runtime-discovered SKT-21 measurements. Independent standard-library tests
  cover state/order/plan races, explicit refusals, URL rejection, version
  negotiation, units and sanitized fixtures. No hardware operations or Socket
  writes are claimed.
- **November mobility, kitchen and local-control discovery: seven new identify-only
  protocol specs.** ALLPOWERS R600 hardware 0.3 gains read-only XOR-framed telemetry;
  RENPHO R-Q002 N gains standard FTMS/CSC parsing with a capture-backed Cycling
  Power distinction, signed power, resistance `/2` and five-byte energy group;
  Sportstech F15/F31 gains strict full/short-frame telemetry with unresolved
  incline/energy units omitted. Felicita Arc and ThermoWorks BlueDOT gain
  defensive kitchen-scale/thermometer decoders, while Ozobot Evo gains current
  native memory/watchers, long-RPC CRC32 and a separate legacy boundary.
  Remootio 2/3 gains the official local WebSocket API v3 with mDNS, encrypted
  AES-CBC/HMAC sessions and synthetic QUERY-only vectors. Every entry includes
  setup, pairing, reset/rejoin and credential boundaries plus independent
  standard-library tests. No output, belt, robot-motion, garage actuation or
  firmware operation was run; unsupported models and writes stay excluded.
- **Two safe crafting-machine protocol specs.** Brother My Stitch Monitor
  machines gain family-level SNMPv1 discovery and read-only HTTPS information,
  status and embroidery-progress monitoring with explicit user-approved TLS
  pinning. Legacy stock Cricut USB cutters gain manual-selection-only model,
  firmware, mat and cartridge queries with independent response parsers. Both
  are reported/untested and include lifecycle guidance and stdlib vectors.
  Motion, design transfer, uploads, push/lens operations, command keys and
  firmware remain out of scope; ScanNCut and Explore Air 2/Bifrost are not
  claimed, and the existing Skitch PP1 spec is unchanged.
- **Personal sensors, buttons and shades: five research-backed protocol specs.**
  Oclean gains exact model-ID Type 0/Type 1/Z1/Air 1 routing, core battery/device/
  time/session layouts, fragmented `*B#` records and Air 1 direct-read fallback;
  Type F remains separate and its lifecycle reads exact DIS identity before any
  calibration, subscription or query. BlueMaestro gains passive v8/v13/v22/v23/
  v27/v41/v42/v43 environmental decoding, with public-capture evidence limited to
  v13/v23 and transmitted-versus-calculated dew point preserved. SensorBlue gains
  the passive 20-byte ThermoBeacon record and numeric IDs without retail-model
  guesses, with manual fff0+numeric-key+length verification instead of automatic
  partial-signal matching. SOMA gains mandatory exact-name V2/V3 selection,
  calibrated V3 position-based open/close and a position-50 Tilt 2 open command,
  with the V3-read-versus-V2-factory-reset collision called out. Flic 2/Duo gains
  Public advertising, fragmentation, per-app full/quick pairing, Chaskey-LTS
  sessions, reliable multi-item event-counter reconciliation and Duo gestures/
  accelerometer/push-twist. Independent standard-library tests use public
  sanitized or synthetic vectors, including malformed, fragment and replay cases.
  BlueMaestro, SensorBlue, Flic, Oclean and SOMA are identify_only pending real
  handlers; Oclean exposes no generic model-routed writes, and SOMA withholds V2
  entities because generic variant selection cannot evaluate the Tilt bit.
  Connected logger/history/settings,
  calibration, schedules, destructive discovery writes and Flic 1/Twist/hub
  transports are excluded; every new spec is honestly marked untested.

- **Replacement manual links.** Replaced four dead PDF URLs with verified
  copies: Breville's current original-Joule instruction book, Victron's current
  SmartSolar manual, the ID107Plus HR manufacturer's FCC exhibit, and an
  Internet Archive replay of Panasonic's TH-32AS610 operating instructions.
- **November discovery follow-up: eight new protocol specs.** Canon PV-223
  gains a Classic RFCOMM/SPP client surface; KING JIM TEPRA Lite LR30, Root
  RT0/RT1 and Brother Skitch PP1 gain BLE protocols. Genki Wave and OP-Z gain
  separate API/BLE-MIDI paths, while Sensirion's newer passive/logger gadgets
  and legacy SHT31 Smart Humigadget remain explicitly split. All are
  source-derived and untested, with setup, pairing, reset and rejoin boundaries
  plus independent standard-library vectors. Destructive design replacement,
  motion, firmware activation and unsupported variants stay out of scope.
- **November research follow-up: three richer LED protocols and three new
  device families.** SPOTLED gains the official one-/three-frame RGB888
  capture, 7280-byte receive-window resume, transient Just Works pairing
  details, FF10 OTA layout and separately scoped PIXELY v2/v3 findings;
  LEDs2RAVE4 is synchronized with it. LOY B3 gains the complete AA55/TLV
  stored-program path, GIF/YSTP01 media, ACK rules, playback and capture-
  confirmed V18-to-V24 resource upgrade, while `08 02 00 00` is correctly
  identified as delete-first-program rather than upload READY. New specs
  cover Eye-Fi's card-initiated secure-receiver contract, Truma iNet X's
  strict-read CBOR transport, and the legacy iNet Box's separate ASCII TRBT
  protocol. Independent vectors cover all five protocol implementations;
  reset, actuation, OTA replay and other unverified operations remain gated.
- **Every device spec now answers the pairing question.** `device.pairing`
  was required only on BLE, and 90 Wi-Fi, LAN, wired-bus and vehicle specs
  had none. Each now says what a client must obtain before the local control
  surface answers it: a TV's on-screen PIN or Allow prompt, a hub's link
  button or printed code, a key only the vendor cloud ever issued (Tuya,
  miio, Roborock, Midea V3, Enphase's JWT), an owner-set admin login, or —
  just as usefully — an open API whose only gate is the network. Each block
  covers the toggles that must be flipped first, the connection limits that
  cause field failures, how a client is revoked, and what the dead cloud
  costs. Seventeen weak BLE blocks were researched again. Five `unknown`s
  are resolved (the HC-05 skimmer's fixed PIN, Mousr, the two UCSD-studied
  alarms, Pebble's numeric comparison). Bose Sleepbuds II and Braun IPL say
  what was searched and stay `unknown`.
  `docs/protocols/pairing.md` gains an "Off BLE" section mapping each gate
  onto the vocabulary. `scripts/test_device_specs.py` now fails any
  non-reference spec without the block. A new
  `scripts/test_pairing_conventions.py` holds the rest of
  the conventions as small predicates, each checked against the catalogue
  and against hand-built specs it must accept or reject:
  - Every block states `security_mode`, `bonding` and
    `enter_pairing_mode.required`.
  - A block beyond "nothing pairs" carries prose.
  - `high` confidence needs hardware or a capture behind it.
  - An exclusive device says how to recover.
  - "Unpair by reset" points at a reset that exists.
  - Link-layer modes appear only on Bluetooth, and `network_join` only on
    Zigbee and Z-Wave.
  - A default PIN agrees with its stated length.
  - Each guide page agrees with its spec on whether pairing is required.

  The new rules caught six specs. iRobot and ThermoPro TP357 claimed `high`
  pairing confidence from open implementations; they are now `medium`.
  BioKey's over-the-air capture is now recorded as `capture-verified`.
  Big Ass Fans, Furbo and the OBDLink MX+ BLE pipe never stated
  `enter_pairing_mode`. Along the way: the Lightify cloud shutdown
  is corrected to 2021-08-31, LG's Revoke Pairing is corrected to drop
  every client, and Reolink's default is corrected to blank. ratgdo is
  corrected: it does not need the opener's learn button. Vendor-app symbol
  names are scrubbed from the Tuya gas sensor, NIU, BMW and Beurer specs,
  and a hub UUID and a partial Tuya gwId are placeholdered.
- **Clean-room scrub and contradiction fixes.** Vendor-app internals are
  replaced by descriptions of their role in the Hisense, Panasonic, Dyson,
  Frigidaire (both), Rabbit Air, LED Space and Braun specs: keystore paths,
  native library names, class and enum names, asset filenames, an internal
  codename. Wire constants that open-source clients publish are now
  attributed to them rather than to an APK: Roku's ECP2 client id to roam,
  Philips' JointSpace key to suborb and haphilipsjs, Panasonic's mask to
  panasonic-viera. Contradictions resolved:
  - The Magic Home and SP108E setup hotspots are WPA with default
    passphrases, not open.
  - Bosch's BLE record is the Nyon (BUI350), not the Kiox (BUI330).
  - Sesame and Divoom setup confidence is lowered on untested specs.
  - The OBD-II adapter's pairing block now matches its BLE method.
  - Frigidaire's command endpoint now agrees with its `commands:` block.
  - Rabbit Air's protocol note now records its partial hardware replay.
- **Piaggio gitamini and reported gita pro BLE profile.** New untested spec and
  owner guide covering 0x9999/0x083B discovery, advertisement TLVs, the full
  custom GATT map, secp256k1 ECDH/AES-CBC command framing, QR/cloud
  registration, offline session-reuse candidate, Wi-Fi provisioning and
  robot-side OTA V2. Pro remains an app-enum variant rather than a separately
  verified retail protocol. No remote-drive command was found; enrollment is
  not claimed to work offline, and crypto runtime behavior still needs hardware.
  Registration/session-feedback subscription now precedes authentication and
  session-key writes in both onboarding flows, so replies cannot be missed
  during the eight-second feedback window. The saved-session exchange now
  specifies both encryption layers, nonce encoding, request/response layouts,
  failure types, and the subsequent read required because command 9 has no
  dedicated success response. The iLEDColor guide's TestPass checksum is
  corrected to 00 6b to match the additive packet sum and the spec. Its native
  animation is now fully mapped: 22-byte item header, raw RGB buffers,
  big-endian frame-rate tail, and the programme/partition and Start/End byte
  accounting that reconciles 18,460 item bytes, 18,484 complex bytes and 18,508
  logical transfer bytes. A complete StartStream request vector and AUTOBABA's simplified 243-byte raw-GIF chunk, including its 196-byte zero-padding rule and little-endian checksum, are included for implementers.
- **Finer categories and better ways to find the right device.** Optional
  `device.category_hierarchy` distinguishes LED displays from illumination,
  laser distance measurement from environmental sensing, and health
  measurements such as pulse oximetry, blood pressure and body composition,
  without changing the legacy flat category used for icons. Optional `aliases`,
  `distributors` and `companion_apps` carry retail names, manufacturer /
  distributor / OEM roles and app-generation guidance into both generated
  indexes; these fields do not loosen radio matching. LEDs2RAVE4 and Lunchbox
  product names, makers and generation-specific design apps are now explicit,
  and the two pixel backpacks are displays rather than lights.

- **Beurer PO60 and BM92 setup and transfer corrections.** The PO60 uses a
  random six-digit PIN on its own display and transfers stored summaries in a
  short `SYNC` window, not a fixed manual PIN or a live-sample stream. An
  existing Android HCI capture is recorded as capture evidence, not an
  end-to-end hardware test. The BM92 guide now distinguishes post-measurement
  saved-record transfer from cuff control / continuous pressure, documents
  user selection and the manual-versus-app MEMORY hold-time difference, and
  links the official BM92 and PO60 manuals.

- **SmartThings owners with Home Assistant are pointed at LocalThings.** The
  SmartThings Hub v2 spec and guide now name
  [LocalThings](https://github.com/mbillow/localthings) (HACS, domain
  `localthings`) as the cloud-free route for the Samsung appliances on the
  hub's account: OCF over CoAP/DTLS (HTTPS on TCP 8888 for 2018–2022 units),
  no Samsung account, and not the hub or its Zigbee/Z-Wave children. The
  spec's `notes` tell a consumer that sees the hub and a Home Assistant server
  on one network to recommend it over the cloud SmartThings integration, and
  `helpful_urls` carries LocalThings and its `smartthings-local` library. The
  hub guide's stale "Edge WebSocket" and "Matter bridge" wording is corrected
  to HTTPS and controller, matching the spec, and the hub's TLS UUID in the
  verification notes is replaced with a placeholder.

- **"Use caution, especially for anything safety-critical", said where it
  will be read.** The README, the docs home and the clean-room scope rule now
  state the line the project had been assuming: these specs are
  reverse-engineered, mostly unverified and maintained in spare time, so every
  value deserves care, and where being wrong could hurt someone they are not
  the tool at all — fine for seeing which breakfast spikes a glucose reading,
  never for deciding an insulin dose, and the same for blood pressure, SpO2,
  gas alarms, doors and anything on wheels.
  Every `category: health` spec now carries a `device.safety_advisory`
  saying so where a client shows it (Beurer PO60, Beurer BM92, the F7/SP001
  oximeter and the Omron family join QardioArm and the Keto-Mojo GK+), the
  Tuya gas alarm carries a `danger` advisory (its buzzer is the safety
  device; a report through Wi-Fi, a hub and an app is not, and the
  alarm-silencing datapoints go behind a deliberate action), and
  `scripts/test_device_specs.py` fails a health spec that forgets the block.
  The Oral-B iO toothbrush, filed under `health`, moves to `personal_care`,
  which is what schema.json says a grooming device is.
- **BiSecur discovery replies are machine-readable.** `response_format` gains
  `xml`, with `xml:<attribute>` identity sources. The BiSecur gateway declares
  its LogicBox MAC and MCP protocol attributes and the `hormann-bisecur` LAN
  token, so a generic UDP listener can distinguish its XML replies from
  Govee's JSON traffic on the same ports.

- **Elgato classic-HTTP lights.** New `elgato-key-light` spec covering mDNS
  discovery, CCT/HSV/scene capability selection, power, brightness, native
  mired white-point control, HSV writes, Key Light Mini battery telemetry,
  identify, setup/reset guidance and signed HTTP firmware upload. The
  mutual-TLS Air MK.2 is excluded explicitly, and scene entities are read-only
  because bare writes discard the running scene. Includes an implementable-spec
  test module and device guide. Sengled's colour-temperature parameter now
  declares its native percent unit so clients need not mislabel it as Kelvin.

- **What a device phones home to, and what blocking it costs.**
  `cloud.egress` records each name (or literal address) a device's traffic
  leaves the LAN for: who opens it (`device`, `app`, `both`), what for
  (`device_cloud`, `firmware_check`, `firmware_download`, `time`,
  `telemetry`, `advertising` …), and `when_blocked` — `impact` on local
  operation, the `effect`, and a `workaround` where one is known — with
  `verification` and a required `basis` for anything unconfirmed. It is the
  structured successor to the free-form `cloud.hosts` strings, which stay
  valid. `scripts/generate_blocklists.py` renders it into DNS lists for
  Pi-hole, AdGuard Home, dnsmasq/OpenWrt, Unbound (OPNsense, pfSense),
  RouterOS and RPZ, in an `updates` profile (firmware hosts only) and a
  `cloud` profile (everything the device contacts); the docs build publishes
  them under `/api/v1/blocklists/`, per device and combined. App hosts are
  never listed; no entry carrying the `time` role is blocked (NTP names are
  redirected to a LAN time server, any other clock left reachable); and a
  name whose spec says blocking `breaks` the device is left out and named in
  the header, even where another spec calls it safe. First filled in for TP-Link Kasa (update
  images from `download.tplinkcloud.com`, the cloud link the device reports
  via the new `get_cloud_info` command, the 2023 reconnect loop and the
  unbind-first workaround), LG webOS (the four Homebrew Channel update
  names; the SDP names that carry the TV's clock and must stay reachable),
  the June oven's OTA hosts, and iRobot's published hosts — which turn out
  to be the account route's, not the robot's, so no list is generated for
  it. New page: Blocking Vendor Updates and the Cloud.

- **Printing: the NIIMBOT D110 print task, BLE print geometry, IPP status.**
  `niimbot-d110` now declares the whole D110 print task as commands a
  generic encoder can render — the `55 55 … AA AA` envelope with its XOR
  checksum, SetDensity, SetLabelType, the one-byte PrintStart, PrintClear,
  PageStart, the four-byte SetPageSize, SetPrintQuantity, PageEnd, the
  PrintStatus poll and PrintEnd, each with its reply id — and
  `protocol_details.niimbot_print_task` carries the three row encodings
  (blank, indexed, bitmap) with a worked example row;
  `scripts/test_niimbot_spec.py` rebuilds every fixed packet and that row
  from the YAML alone. The three BLE raster printers (NIIMBOT D110, cat
  printer, Fichero D11) declare `print_geometry` (dpi, head dots, bytes per
  row) so a label composer reads the canvas by key. `ipp-network-printer`
  moves from identify-only to a status read: one RFC 8010
  Get-Printer-Attributes request for state, reasons, marker levels and
  loaded media, with the wire encoding in `protocol_details.ipp_status`.
- **`advanced` on network commands.** Top-level `commands` entries (UDP,
  HTTP, MQTT, SOAP, CoAP and TCP-JSON invocations) now declare `advanced` and
  `advanced_reason` under the same contract as a BLE characteristic's command
  and an `http_endpoints` entry: an advanced invocation must carry its
  reason, and the schema rejects one that does not. The JuiceBox
  current-limit commands were the case: the flag validated only because
  command objects are open, so a schema-driven consumer could have drawn a
  one-tap control for a write that sets more current than the wiring
  carries.
- **Bluetooth Classic, first-class.** `device.protocol` gains
  `bluetooth_classic` for BR/EDR devices — SPP printers, Classic OBD dongles,
  headphone control channels, the Quin pill box — which until now were filed
  as `ble` with a paragraph of apology or not filed at all. With it:
  `device.transport: rfcomm | l2cap | hid`; a `bt_classic_inquiry` discovery
  method (name, class of device, SDP service UUIDs, whether the device must be
  put in discoverable mode); a `bt_classic_pairing` setup method for "pair it
  from the host's Bluetooth settings"; `rfcomm` and `l2cap` on
  `commands[].transport`, `rfcomm` on a setup step's `request.protocol` and
  on a DFU `transport`; and a top-level
  `bluetooth_classic` block that names the SDP profiles, which one carries the
  control surface, whether its socket is opened **secure or insecure** (the
  flag that decides whether a pairing dialog appears), and the serial stream's
  framing and timing. Top-level `commands` on a byte-stream transport carry
  the BLE `value`/`template`/`parameters` envelope and a `response` frame
  (`prefix`, `length`, `format`), because RFCOMM has no message boundaries and
  a protocol with no length field is splittable only that way. The block
  counts as an access surface. Convention tests require a `device.pairing`
  block and a `corebluetooth` `host_compatibility` verdict on every Classic
  spec (CoreBluetooth has no RFCOMM; the vendor's iOS path is MFi or nothing)
  and that the control profile states `secure`. New page
  `docs/protocols/bluetooth-classic-common.md`; spec-format section; spec
  evolution P17. `quin-pillcalendar` (Quin / Daviky A170 and A1310 pill boxes)
  is the first spec written against it; `brother-ql-1110nwb`,
  `obd2-bluetooth-adapter` and `obdlink-mx-plus` are migrated off their
  workarounds. The mobile Rust `Protocol` enum preserves the value verbatim;
  the app does not open RFCOMM sockets yet, and its BLE matcher does not yet
  honour `ble_role`.
  A same-day adversarial review then reshaped the stream half: frames the
  device sends unprompted (`serial.unsolicited`), reply `correlation` and
  `max_in_flight`, a real length-prefix description, hex `line_terminator` /
  `prompt` / `command_terminator`, `rx_start_bytes` / `tx_start_bytes` and an
  enumerated `resync`, `response.expected` for commands the device does not
  answer, `initialization` steps that send a top-level `command`,
  `bluetooth_classic.pairing` for a spec's second radio,
  `bluetooth_classic.variants` and per-profile `variants`, `commands_from`
  for a serial link that reuses a GATT characteristic's commands,
  byte-envelope parameter vocabulary (`endianness`, `min_length`,
  `max_length`, `allowed`, `labels`) on top-level commands, and
  host-compatibility vocabulary for Classic verdicts (`link`, stack
  `iobluetooth`, symptom `no_transport`, `cause: {missing_api}`, workaround
  `vendor_mfi`). Inquiry matchers now narrow a name rather than OR with it.
  Profile roles gain `media_control` and `undocumented`; DFU mechanisms gain
  `vendor_serial`; setup steps take `l2cap` and a `command`.
  Description-only initialization steps remain valid for handshakes whose
  bytes cannot be declared, matching the field's documented contract.

- **Thirty-five device specs and the November protocol follow-up.** New
  Bluetooth Classic profiles cover 94Fifty basketball, AB Shutter remotes,
  Anker soundcore, the Classic Beddit tracker and Brother P-touch Cube.
  New BLE profiles cover Acaia, AC Infinity, Anova, Beddit 3/3.5, Blueair,
  BlueDriver, Blueriiot, Boosted, Eurotronic, Even G1, Exway, Fisher-Price
  Lumalou, Gocycle, Hestan Cue, HT36, HumsiENK, InMotion, Insta360, iopool,
  Joule, Kinsa, LEGO Smart Play, Lippert OneControl, Marshall, Meizu MYVU,
  Pix Backpack and Weber iGrill. Big Ass Fans gains separate firmware-3.x
  protobuf and legacy SenseME profiles, selected by advertised capability
  rather than product name. Furbo gains its TUTK V2/V3 and BLE-onboarding
  map, with model-specific Furbo 2 RTSP and still-unproven offline credential
  reuse stated honestly. Eye-Fi's expanded receiver research now covers
  credentials, resume, TAR safety, direct mode and mounted-card records with
  synthetic test vectors. Lutron and TP-Link scheduling, Truma strict-read
  transport and Piaggio's Mini/offline boundaries are structured research
  notes. AUTOBABA gains live GATT property evidence (but no display-command
  claim), CHEF iQ separates bonding/ownership/probe registration, and Quin
  gains its A170/A1310 manuals and discovery troubleshooting. Every new spec
  is marked untested except for the specific evidence named in its testing
  block; no owner identifiers, app keys or decompiled source are included.

- **LOYPRO identity without the FFF0 collision.** The shared
  `0000fff0-0000-1000-8000-00805f9b34fb` service is no longer an identity
  signal anywhere in the catalogue: it activated 16 unrelated specs for
  a LOY-prefixed display. A separate `loypro-led-display` candidate now matches the
  explicit LOY prefix and stays identify-only until read-only GATT/model
  evidence arrives. JLX's secondary `fff3` channel and stock SIG services
  are declared without assigning them a command role, and its guide now
  reflects the live LDM330 evidence and BlueZ `0x2b3a` workaround.

- **TV remote keys beyond the D-pad.** The entity `key` vocabulary gains
  `power_toggle` (the raw power key beside a stateful Power switch), the
  discrete transport keys `play`, `previous`, `next`, `record` (`pause` and
  `stop` are shared with the treadmill card), `num_0`…`num_9` and the colour
  keys `red`, `green`, `yellow`, `blue`. The Sony, Vizio, Samsung, Hisense,
  LG, Panasonic, Philips and Android TV specs key their Power Key / Standby,
  transport, digit and colour buttons with them, so a consumer lays out a
  keypad and a transport row without matching display names.

- **Firmware update, declared.** `features[type: firmware_update]` now
  requires a `dfu` block covering the update stack(s) (closed enum:
  Nordic Secure/legacy DFU, MCUboot SMP, TI OAD, Telink, Silicon Labs,
  Espressif, JieLi and others). It also states image signing and source, how
  the device enters update mode (and which `advanced` command or HTTP
  endpoint does it), how the device appears in update mode (name, service,
  address offset, SoftAP, advert flag), which GATT services belong to the
  update path, and what an interrupted update leaves behind. A consumer
  checks `dfu_mode` before identification, so a bootloader is shown as
  "this product, mid-update" instead of an unknown device or a controllable
  one. `registries/dfu-signatures.tsv` holds each stack's UUIDs and default
  bootloader names, so any bootloader is recognisable. The new page
  `docs/protocols/firmware-update.md` gives the per-stack behaviour with
  sources. `http_endpoints` entries can now be `advanced` (WLED `/update`,
  Rachio `/fwupdate`). A `features` entry can be scoped to some `variants`,
  so a family whose boards update differently (hello-fairy) states each
  board's path. The DFU-capable specs in the catalogue declare the
  block, and DFU-entry opcodes that lived only in prose are now `advanced`
  commands.

- **Alternative credentials, bit fields, frame selection, per-unit scales
  and narrowed UDP probes** (PR #61 review). Root `auth_schemes` plus a
  command's `auth` list let one command accept either of two credentials.
  Sony Bravia's 56 commands take the PSK or the PIN-pairing cookie, and PIN
  pairing is now an executable `act_register`. `issues_credentials` gains
  `reply_cookie` (a Set-Cookie token) and `user_entered` (a value the user
  types in). BLE `format` fields gain `mask`, characteristics gain
  `format_match`, and the number-semantics block gains `unit_scales`:
  Hotwired's battery gauge and CC-only status decode are declared, and
  the Mi Scale's lb/jin readings scale correctly. `udp_broadcast` gains
  `response_match` and `platform_fallback`, and `ssdp` gains
  `platform_fallback`: the Yeelight cube no longer ties with every
  Yeelight bulb.

- **`headers` on a network command, and a literal `body` for HTTP.** A
  command can now say which request headers it sends, with the same `{name}`
  substitution as `body` and `path` — so a bearer credential (`AUTH:
  "{auth_token}"`, `X-Auth-PSK: "{psk}"`) rides from a `credential:`
  parameter instead of living in prose. Vizio SmartCast's 49 commands and
  Sony Bravia's 56 declare theirs; Vizio's key presses became literal
  `KEYLIST` bodies, its pairing became `pair_start`/`pair_confirm` with
  `issues_credentials`, and its three bare state paths became authenticated
  `get_*` commands. Sony's JSON-RPC state reads are `commands` entries with
  their POST body. The schema now requires `path`+`method` on `transport:
  http`, `body` on `tcp-json`, drops `ble` from the network transport enum,
  and gives network parameters the BLE `auto`/`checksum_start`/`checksum_xor`
  vocabulary (magic-home's `sum_checksum` was a spelling nothing knew).
  `state_command` is defined as a NAME that must resolve to a `commands`
  key, an `http_endpoints` name or a characteristic command, and a test
  enforces it; another diffs every literal `body` against its
  `example_body`, and lg-webos gained an `example_body` on all 32 commands.

- **Discovery beyond mDNS and SSDP, declared.** `udp_broadcast` gains
  `multicast_group` and `listen_port` (Govee sends to 4001 and hears replies
  on 4002; Yeelight probes a multicast group on 1982) and a documented
  `tlv:`/`json:`/`header:` dialect for `identity_mapping.source`; the Govee
  RGBIC and both Yeelight specs declare their probes and the `govee-lan` /
  `yeelight-ssdp` `lan_protocols` tokens. A new `ws_discovery` method
  carries the WS-Discovery Probe ONVIF devices actually answer, with
  `onvif.yaml` as its `platform_fallback`; the dead
  `urn:schemas-onvif-org:service:Media` SSDP target is gone from all four
  camera specs, and the three vendor ones identify by their IEEE MAC blocks
  (`medium`, with the working shown). `identification.ssdp_match` narrows a
  shared search target on the description document the way `mdns_txt_match`
  narrows a service type (Hisense: `manufacturer == Hisense`). Logitech
  Harmony's four unsendable http commands became a `websocket` block with
  the hbus frame and seven commands transcribed from aioharmony;
  yeelight-cube-lamp no longer claims `_miio._udp` unnarrowed; Bambu Lab
  declares `mqtt.transport_security: tls`.

- **`registries/shared-service-types.tsv`** — the mDNS types and SSDP
  targets that prove nothing on their own (`_hap`, `_http`, `_googlecast`,
  `upnp:rootdevice`, `MediaRenderer:1`, `_matter`, `_meshcop`, ...), one row
  with a reason each, so a consumer's "never promote on this alone" list is
  a registry refresh rather than a code change. Tested by
  `scripts/test_registries.py`; documented in `registries/README.md`.

- **The printer/display family's wire contracts are declared, not described.**
  Twelve of GAPS.md's "mobile handlers' schema asks" were places where a
  handler hard-coded bytes the spec only narrated. `cat-printer` and
  `cat-printer-mxw01` now carry `commands:` on their control characteristics
  (opcode set, lattice markers, the A3/BE/A9 payload bytes, `set_energy` with
  its endianness stated, `draw_bitmap` as a 48-byte row); `fichero-d11-printer`
  declares its ten `10 FF` opcodes, wake-up, `GS v 0` raster and form feed once
  and shares the block between its two write characteristics by YAML anchor;
  `idotmatrix` moves the 4096-byte framing onto 0xFA02 — where the app writes —
  and declares `upload_image_chunk`/`upload_gif_chunk` with the header's
  display-time and material-type bytes as defaulted parameters;
  `bluetooth-led-name-badge` turns `write_badge_data` into the 64-byte header
  template with the nine-entry mode table as `allowed`/`labels`;
  `magic-display` gives DATS's `link_flag` its two values and labels. Every
  byte is `verification: reported`, from the open-source clients each spec
  names.

- **`auto: crc8`** — CRC-8 poly 0x07, init 0x00, no reflection, no final xor
  (CRC-8/SMBUS), over the same `checksum_start` span as the other roles. The
  cat printers put it after the payload only (`checksum_start: 6`). A whole
  algorithm as one enum value, for the reason `crc16_modbus` is.

- **`framing.scheme: length_prefixed_le16`** — a two-byte little-endian
  length of the logical packet, then the packet, split into `max_chunk_size`
  writes. Registered beside `daniao_fragment` so `rabbit-air-purifier` can
  declare its GATT channel as an ordinary `services[].characteristics[]`
  entry (`properties: [write, indicate]`) instead of keeping the UUIDs in
  `protocol_details` where nothing parsed them.

- **`role` on a BLE characteristic** — `command | bulk | stream | notify`,
  optional, for a service with more than one writable characteristic. Magic
  Display's bulk channel was being picked by the string "WRITE2" in `name`.

- **More fields on the `image_upload` feature, and a `raster_print` marker.**
  `max_palette_colors` (absent = no constraint; 2 on the seven 1-bit devices,
  so an editor stops applying one codec's 16-colour ceiling to all of them),
  `max_payload_bytes` (the badge's 8192-byte flash), `print_density` and
  `paper_type` (`allowed`/`labels`/`default`/`command`, on the Fichero),
  `print_geometry` and `media[]` (Brother's head geometry and the DK roll
  table, promoted out of `protocol_details` and extended to every roll
  brother_ql lists for the model). `features[].type: raster_print` says the
  upload IS the device — a raster printer resolves no entities and a consumer
  keeps it anyway; declared beside `image_upload`, never instead of it, on the
  five raster printers.

- **A role binding may fix arguments: `entities[].commands.<role>` is a name
  or `{command, values}`.** A role could name a command and nothing else, so
  a device whose verbs are one opcode plus a selector byte could not express
  itself — FTMS stops and pauses with the same `stop_or_pause` write, told
  apart by its `control` byte, and the two bytes lived in a consumer's widget
  (S-13). The object form binds the command and the literal; `values` keys
  must be parameters the command declares. String bindings are untouched.
  `ftms-fitness-machine-service` carries the worked example; the UREVO UR
  class gained the button entities its `ur_*` verbs lacked.

- **`entities[].bands` — the vendor's own verdict thresholds** (S-19). The
  mobile consumer banded every radon, CO₂, VOC and humidity reading with one
  vendor's shipped defaults. The key states them per entity, in the entity's
  unit, as `{level: good|fair|poor, above?, below?}` with a two-sided form for
  humidity's good-in-the-middle shape. `airthings-wave-family` declares the
  100/150 Bq/m³, 800/1000 ppm, 250/2000 ppb and 25/30/60/70 %RH defaults its
  own UI-settings command reads back.

- **`device.managed_by` and `identification.platform_prefixes`** (S-09). A
  spec can now say its devices are driven through a controller — which spec
  documents it and how to recognise it among scan results — and a spec that
  covers a product line behind one discovery protocol can carry the
  platform-string → pictogram table (with a per-row `spec` hand-off and
  `verification`) that the consumer held as a Dart list. `unifi-protect-camera`
  points at `ubiquiti-unifi-device`, which now lists seventeen Ubiquiti
  platform prefixes with their evidence; pytest checks both references resolve.

- **`payload_formats.<name>.envelope` — an outcome envelope as data** (S-08).
  "HTTP 200, read the verdict from the body" was six prose parse rules on the
  Hue bridge, transcribed by hand into a transport class. The block declares
  the container, the success/error keys, where the error type and text live,
  and classifies error types as `retry` / `repair` / `precondition` /
  `terminal`. `hue-bridge` carries its 101 / 1 / 201 rules that way; the prose
  stays beside it.

- **`initialization` steps declare `subscribe`, `when`, `description` and
  `notes`, and the step object is closed.** Six specs already used the first
  three and nothing said what a consumer should do with them: `subscribe:
  true` is an operation (SmartDawn opens both notify channels before anything
  is sent), a step with only `description` is a handshake a client must
  implement itself (Schlage's per-session SPAKE2), and `when:
  before_each_command` states as data what KingSmith's MC-21 demands — its
  ODM pre-amble before EVERY control-point write, not once per connection.
  The array's description now says which steps are executable and which are
  documentation.

- **`device.identification` is closed, and declares `notes`,
  `zigbee_model_id`, `zigbee_manufacturer_names` and `zwave_manufacturer_id`.**
  Three specs kept their advertised names under `advertisement_names`,
  `local_name` and `local_name_contains` — keys no scanner reads — and
  validated while matching nothing (R-221). Forty more carried an
  `identity_keys` duplicate of `discovery.identity`. The stray keys are gone
  (names renamed to `local_names`, a substring test moved to the discovery
  matcher, prose to `notes`, catalogue material to `protocol_details`), the
  near-miss test names the key that was meant, and the two Zigbee/Z-Wave
  identification signals that were real are declared rather than swept.

- **`personal_care` joins the `device.category` closed vocabulary** (additive,
  minor). The first IPL hair-removal specs (FOREO Peach 2, Braun Silk-expert
  Pro 5, Silk'n Infinity) landed on a vocabulary with no grooming/cosmetic
  bucket — they were filed `other`/`health`, and `health` misfiles a cosmetic
  device as medical. `personal_care` covers IPL handsets, microcurrent toners
  and the like; `health` stays for medical-adjacent devices (oximeters,
  blood-pressure monitors). Consumers that do not recognise the value degrade
  to the generic icon, exactly as an unknown category does today.

- **`name` and `role` on every setup method, where a device has more than
  one.** `setup.methods` was described only as "first is preferred", and
  preference turned out to be too weak a word for what the 25 multi-method
  specs were putting in it. Three genuine ways to hand one purifier its Wi-Fi
  credentials sat in the same shape as a flow that applies only to hardware
  sold before 2019, and as one that has not worked since the cloud was
  switched off. Rendered as a flat list, every one of those read as *pick one*.

  `role` is now the field that says which kind each entry is — `primary`,
  `alternative`, `variant`, `historical` — and `name` is what a reader chooses
  by, because `type` answers "what protocol does it speak" and two methods on
  one device routinely share it (both Rachio generations are `softap_http`).
  The schema requires the pair once a spec lists two or more methods.

- **`stages`, for a route that takes more than one phase.** "Plug in the
  Ethernet" and "press the link button" are both required and happen in that
  order; listed side by side as sibling methods they read as a choice, and a
  reader does one of them and stops. Eight routes were shaped that way — the
  Hue and Lutron bridges, the SmartThings hub, both ovens, the Bravia, the
  Tuya soil tester and the Mi scale — and each is now a single method carrying
  its phases in `stages`.

  A stage is a method in miniature and `$ref`s the same definition, so it
  keeps its own `type`, prose, detail block and steps: folding Hue's two
  phases together does not lose that the first half is `wired`, or that the
  second is the half that issues credentials. Stages do not nest, carry no
  `role`, and a method has `steps` or `stages`, never both.

- **`device_class` on a BLE characteristic's `format` fields** (additive). A
  spec could say what class a *control* is (`entities[].device_class`) but
  not what class a *reading* is, so the one consumer that registers readings
  with a home-automation platform was deciding between `battery`, `humidity`
  and `temperature` by grepping the field's name for `batt`, `humid` and
  `temp`. The key now lives on the field too, and both places `$ref` one
  `$defs/device_class` definition so the two are spelled alike; a test checks
  that a field and the entity bound to it agree. Stated on the fields the
  next bullet adds and on nothing else yet.

- **`format:` blocks for the sensor readings that had none.** Seventeen BLE
  specs declared `sensor`/`binary_sensor` entities on characteristics that
  carried no `format`, so a binding-only consumer listed the tiles and could
  never fill them. Eleven of those now decode: the SIG Battery Level,
  Temperature and Humidity characteristics (LYWSD03MMC, iTag, Gerbing,
  SwitchBot, TTLock), the Concept2 PM5 status frames from the vendor-published
  interface definition, the Onewheel big-endian shorts from pOneWheel, the
  iBBQ probe stream and battery reply, the Mi Scale v1 weight frame and v2
  body-composition frame, the iTag button event, the Hotwired `CC` status
  report, and the Niimbot D110 heartbeat. The other six — Astral, Chef iQ,
  Fardriver, Motool, Spider Farmer, and the S400's encrypted CSV — are
  framed, multiplexed or encrypted streams one flat offset table cannot
  describe; each now says so in `remaining_unknowns`, with the offsets that
  ARE known, rather than carrying a binding that can never resolve.

### Changed

- **November 15 evidence corrections for Amcrest/Dahua and Ambient Weather.**
  Amcrest's documented CGI/RTSP profile now also records the app's separate
  NetSDK/DVRIP TCP 37777 surface, with native framing explicitly unknown and no
  claim that the CGI facts were wrong. Ambient Weather's awnet package is
  corrected to `com.dtston.ambienttoolplus` 1.1.29, and its research notes record
  the app-derived BLE onboarding service/TX/RX UUIDs and write/notify roles.
  Provisioning payloads, credential protection, pairing and model coverage remain
  unknown; no completed BLE provisioning client is claimed.
- **FOREO Peach 2 replayed on hardware; Pro is app-gated only.** An
  independent BLE client drove an active PEACH2 F.REV.K from the spec: the
  GATT table matched exactly, and a direct `0AD0 06` Pro write was accepted
  and persisted with no account, so `device.testing` is now `verified` /
  `minimally-verified`. FFF1 `0A01` is corrected from "IPL intensity" to the
  T-Sonic vibration motor (renamed `set_tsonic_level`); IPL intensity is
  handset-only. Cooling profiles are documented as fixed per-firmware rows,
  and the flash-voltage and NTC safety tables gain confirmed read formats with
  deliberately no write templates. Locked-unit activation remains untested.
- **Research sweep 2026-11-14: ten specs synced with newer research notes.**
  Lutron Caséta pairing now starts from the public initial LAP certificate and
  a 180-second physical-access window (it previously claimed 8083 needed no
  client certificate). Kasa gains reboot, factory-reset and gated firmware
  commands, and its firmware URL comes from the app, not the cloud. Orbit
  B-hyve firmware metadata is fetchable without a login. SwitchBot gains its
  account key-provisioning route and public firmware bucket. TTLock documents
  the full local key set. The Mi Band 7 no longer claims the legacy 00000009
  handshake; its chunked FEE0 channel is recorded from a public capture.
  LYWSD03MMC gains the Telink Flasher bindkey route, and the
  keeping-devices-alive guide no longer calls post-2025 units unflashable.
  Furbo's "no traffic leaves the house" claim is weakened to match the TUTK
  master-server lookup, and Instant Pot's Cancel is no longer implied to be
  an emergency stop. Kwikset Kevo facts checked only against the app move from
  `confirmed` to `reported`. Everything new is `reported` or `hypothesis`; no
  `device.testing` status changed.
- **PicoBrew and Wink local-control claims are bounded by current evidence.**
  PicoBrew no longer presents session-log closure as an emergency stop or host
  tests as appliance verification; the blank-screen heater warning and
  unintended firmware-delivery risk are explicit. Wink's stock API is
  cloud-gated, while rooted MQTT is limited to already-rooted Hub 1 firmware
  2.49/2.66 with already-paired devices. No durable Hub 2 path is claimed.
- **BLE matching tightened from the collision research.** Bare FFF0 was
  already excluded from identification; this pass closes adjacent paths.
  CoolLEDX and ThermoPro now use exact advertised names, so incompatible
  CoolLEDM+ generations and unlisted TP-prefixed products do not inherit their
  commands. UREVO and KingSmith require documented family names before FTMS
  routing instead of claiming every 0x1826 peripheral. Magic Display requires
  its 54 52 00 27 manufacturer prefix rather than generic Quintic FEE9, and
  OBD no longer identifies arbitrary HM-10 FFE0 serial modules. Regression
  tests exercise both accepted names and negative collision cases.

- **First-party manual confirmation for TP-Link Kasa, Hue Bridge and JLX.**
  Kasa bulb, single-plug and per-outlet power-strip switching and state
  readback are now confirmed, without promoting unexercised bulb brightness,
  energy, scheduling or provisioning paths. Hue link-button pairing and basic
  per-light on/off control are confirmed on BSB002; brightness, authenticated
  CLIP v2 and other bridge generations retain their previous scope. The JLX
  LDM330 measurement flow was confirmed again, with LDM130 and the unknown
  angle/error/secondary-service surfaces still untested. Stale no-hardware
  statements in the Kasa guide and JLX research notes are corrected.

- **A BLE command declares `value` or `template`, never both** (schema
  `not: {required: [value, template]}`). xkglow-chrome's `set_rgb_color`
  carried a fixed red beside a parameterised template; the encoder sent the
  constant, the zone/RGB controls did nothing, and the light lost its
  `set_color` role (R-141/R-214). The command is now the template with `zone`
  defaulting to zone 1, and the light's `turn_on`/`turn_off` bind separate
  fixed `turn_on_white`/`turn_off_black` commands.

- **`discovery.methods[].ble.manufacturer_data.pattern` is measured after the
  company-id bytes**, and its description says so; `mask` must match the
  pattern's length and `masked` compares `payload & mask == pattern & mask`.
  Nine matchers disagreed about the origin (S-06): the four company-id-21076
  "TR" specs — ideal-led, magic-display, shining-glasses, shining-mask — had
  repeated the id inside the pattern and are now `0061`/`0027`/`0041`/`004e`,
  which is the only thing that tells them apart. A convention test catches a
  pattern that begins with its own company id.

- **A BLE command parameter's enumeration is `allowed` + `labels`; `values`
  is rejected there.** Nine parameters in elk-bledom-led-strip, lotuslamp-x
  and wl-smartled-pixel-strips wrote the decode-side `values: {0: off, 1:
  on}` table that reaches the block through `number_semantics` (S-04); a
  consumer implementing the declared vocabulary drew a 0–255 slider over a
  two-position switch.

- **UUID fields are lower-case throughout the catalogue** — 154 `uuid` /
  `characteristic` / `service_uuids` values in eight specs (bosch-ebike,
  braun, kwikset-kevo, nuki, oral-b-io, safetech, thermopro, xkglow)
  re-spelt, hyperice-hypervolt-plus's handshake characteristic among them
  (S-03) — and a convention test pins it.

- **The three LOY SPACE / popled.cn specs no longer tie three ways on every
  `YS*` scan** (R-223). All three vendor apps filter on the same `["YS",
  "TL"]` prefixes and service 0xFFF0 and nothing on the air tells the
  products apart, so autobaba-led-backpack is the family fallback and claims
  the BLE signals; nyan-bt-image-controller and led-space state the tie in
  `remaining_unknowns` and claim none (led-space's discovery is now its real
  path, the UDP 9090 dev_info probe). divoom-pixoo's identification is
  `local_name_prefixes` plus `default_port: 9000`, with the setup-time BLE
  advertisement as a `ble_scan` discovery method instead of `none` (R-220).

- **Setup methods are ordered for a reader working down the list**, not by
  when they were written: the recommended route and its alternatives easiest
  first, then hardware-specific variants, and anything that cannot be
  completed today last. Easiest means fewest obstacles — no vendor account
  beats an account, and a replayed flow beats one nobody has run. Reordered
  where that was wrong: the Denon leads with Ethernet rather than on-screen
  Wi-Fi entry, the devolo migration route comes before the inclusion flow that
  died with the cloud, and Rachio leads with the Gen 3 units still being sold.
  `scripts/test_device_specs.py` enforces the mechanical parts of the rule.

### Fixed

- **Lock, home-control and LAN protocol audit.** Correct Nuki's variable PIN
  lengths, keypad response direction and door-state sentinel; Schlage's
  indication subscription; TTLock's separate Battery Service; SESAME's
  application requests and mechanical-status semantics; SafeTech's nine-byte
  password frames; SwitchBot's schema-supported discovery and model-specific
  response/advertisement layouts; and eQ-3's status offsets and temperature
  limits. Yale/August moves pre-encryption application frames out of executable
  bindings until a stateful transform exists, documents independent persistent
  TX/RX CBC chains and the exact secure-handshake checksum, and supplies
  synthetic on-wire vectors. Document Kevo's ten-second second-generation
  reset, BIO-key's capture scope, devolo's cached-credential local route, and
  the wired Security+ 1.0/2.0 boundary without restoring a learn-button
  requirement. Replace invented WeatherFlow and Bambu discovery with their UDP
  contracts, keeping passive NOTIFY as the safe default and the active M-SEARCH
  explicitly unsupported while response filtering is unavailable. Reverse
  Bambu's MQTT directions, decode Yeelight's string results and reverse-TCP
  music mode, scope Divoom's token to port 9000 while declaring its port-80
  JSON API, allow Kasa in-place rejoin, remove Hisense's generic Cast matcher,
  and document Sony's speaker target selection. Independent vectors cover the
  frame, discovery and parser changes. Static findings remain `reported`;
  existing hardware evidence, newer research and all rejected hypotheses stay
  intact.
- **Capture and firmware protocol audit.** Corrected twelve protocol contracts:
  Airthings multi-block history/tails/request offsets/clock domains, iDotMatrix
  primary-service/GATT/pixel framing, badge acknowledged-write timing and flash
  budget, ThermoPro TP9xx scalar and battery layouts, INKBIRD history and OTA
  reassembly, Flowtoys RF/USB-update framing, Vector onboarding and battery
  schema, Veryfit real-time/battery/set-time layouts, M6 standard battery,
  Ignis base64 firmware containers, Spectra manual-only discovery, and Pebble
  framing/serial/PPoGATT roles. Existing docs pages now match. Independent
  standard-library tests use public sanitized or invented vectors throughout;
  all protocol changes remain reported/untested rather than hardware-confirmed,
  and unresolved transforms, units, discovery candidates and update recovery
  behavior stay explicitly open.
- **New hardware evidence corrects five LED-panel specs and FOREO Peach 2.**
  iLEDColor now declares its live A950 command path, write properties,
  Connect/TestPass vectors, advertised geometry and successful static/animated
  uploads. SPOTLED uses notification-based initialization, accepts type-4
  finish acknowledgements and no longer treats every PauseSending as an MTU
  error or every advertised frame limit as a proven transfer ceiling. AUTOBABA
  panel dimensions are little-endian, with validated brightness and raw-GIF
  uploads. A later LOYPRO information response confirms 48x16 geometry and
  car_linkage/brake capabilities, upgrading it from identify-only to a
  minimally verified supported spec without assuming an accelerometer or
  wiring. iLEDColor's active animation is now distinguished from the earlier
  GIF-container ACK path: the working form uses vendor-native raw-RGB frames
  and durations, and SPOTLED additionally rejected three-frame/playlist writes.
  Peach 2's security and activation characteristics move
  under the capture-confirmed FFF0 service, its new cooling write takes seven
  bytes, and untested activation, wake-up and OTA assumptions are marked as
  such. A follow-up app/capture analysis adds exact model-specific names
  (including PEACH2Duo), the 500 ms security-access delay, body/head NTC and
  vibrator characteristics, and Duo mode bytes. Pro mode is now described as
  an app-side subscription/test-device gate whose direct firmware acceptance
  is unproven, rather than an unconditionally available command. Device guides
  and confidence labels are aligned with the evidence.
- **Enphase XBee provisioning is more precise.** The nested decompile adds
  exact framing of the gateway-serial write (`07`, serial length, ASCII
  serial) and read request bytes for link key, Envoy serial and telemetry. It
  also shows
  the generic `password` default and the provisioning manager's `030609`
  constructor path are different flows, so the spec no longer presents one
  password as universal. The integration stays supported for discovery and
  encrypted status queries 4, 5 and 8, rather than being misclassified as
  identify-only: the mobile client implements that path, while a live unlock
  and all provisioning/control writes remain unverified. The documented radio
  is XBee 3, not XBee Series 2, and Communications Kit 2 is a separate,
  unclaimed profile.
- **AUTOBABA's secondary `5833ff…` service no longer has a maintenance-only
  label.** The analyzed LOY SPACE display path uses `FFF0`; secondary-UUID
  reports on other hardware range from SBH OTA to authenticated/ELS control.
  Its role on this backpack remains unknown, so the spec and guide now reject
  display, authentication and firmware writes there rather than implying one
  unverified role.
- **A misspelt command-parameter key is a validation error.** BLE and network
  command `parameters` objects are closed (`unevaluatedProperties: false`, so
  the `number_semantics` keys still count): `mx: 100` used to validate while
  the bound silently vanished. Network parameters gain `min_length` /
  `max_length`, which osram-lightify-gateway already used undeclared.
- **YAML 1.1 boolean keys.** PyYAML reads an unquoted `on:` key as `True`, so
  the JSON API published wled-controller's state mapping as `{"True": ...}`
  while YAML 1.2 consumers read `on`. Quoted there and in lg-webos, and a
  convention test refuses any boolean key.
- **Rabbit Air's BLE example frame** is `1200` (18 bytes), not `0d00`; a test
  derives it from the payload.
- **`build_index.py` checks the schema once, not once per spec.** `--check`
  goes from ~90 s to ~7 s and the test suite from ~8.5 min to ~2 min.
- **DIAL is a shared identifier.** `registries/shared-service-types.tsv` now
  lists both DIAL search targets. Every smart TV and streaming stick answers
  them, and sony-bravia and vizio-smartcast each claimed one, so a consumer
  treating them as vendor identifiers tied every Roku TV with a Sony and a
  Vizio, and named a Chromecast a Sony Bravia.
- **Labels name a range as well as a list.** A BLE command parameter's
  `labels` pair with its `allowed` list when it has one, and otherwise with
  its contiguous `min`..`max` range, one per value, `min` first — so a
  two-position switch is `min: 0, max: 1, labels: [off, on]`, and `allowed` is
  kept for sets with gaps. The schema rejects `labels` with neither, and the
  test suite checks the count matches. Every contiguous `allowed` list in the
  catalogue (57 parameters across 18 specs, e.g. `allowed: [0, 1]` beside
  `labels: [off, on]`) is now written as `min`/`max`, and the test suite
  rejects a contiguous list, so `allowed` only ever means a set with gaps.
- **Wrong bytes and wrong matchers found while checking the review.**
  - iKettle's `boil`/`stop` bodies were decimal command IDs written as
    hex (`21`/`22`, which are other real commands). They are now
    `15`/`16`, every ID is spelled "0x15 (21)", the 2.0 gets its own
    hard reset and a `reset_wifi` command, and the 3rd-generation base
    reset is labelled as such.
  - Shining Mask's scan pattern is `004a`, not `004e`.
  - led-helmet-display's "name prefix" was an OTA project number; it is
    now identified by its `54 52 00 74` manufacturer data, not by
    JieLi's generic `ae00`.
  - hello-fairy's ESP32 variant no longer identifies on a GATT-only
    Silicon Labs UUID.
  - m6's `…dcca9d` UART UUIDs are confirmed from the firmware (not a
    typo), and it identifies by name and manufacturer data rather than a
    service it never advertises.
  - Nuki's Opener, Smart Door, Door Sensor, Keypad and 5th-generation
    Smart Lock are separate top-level GATT services from the official
    APIs. The "Keypad" and "Door Sensor" UUIDs were other products'.
    Paired locks and Openers are found by their iBeacon.
  - ThermoPro's update applies to the TP980 only.
  - SwitchBot's update stacks are mapped per model group, with an
    `enter_ota` command.

- **PR #61 review and follow-ups.** Nuki's keyturner GATT is now three
  top-level services (Initialization, Pairing, Keyturner). The pairing and
  command services used to be listed as characteristics of the
  initialization service. Hotwired no longer claims 0xFFB0 as an advertised
  identification signal. UniFi Protect's host prefix is `UDMPRO`, not
  `UDM`, because the base Dream Machine does not host Protect. Vevor
  VT256's SSID identity key, lost with `identity_keys`, is back as
  `discovery.identity`. AdMore's `enter_dfu` is `advanced`. Every 128-bit
  UUID in the specs and docs is lowercase, and a test keeps it that way.

- **mopeka-pro-check-ble: two procedures that were not factory resets.** The
  block said `applicable: unknown` and `effect: no documented factory reset`
  and then listed two procedures anyway — waking the sensor with the SYNC
  button, and re-syncing a display monitor to a different sensor. Neither
  clears anything on the sensor, and the second one is performed on a
  different piece of hardware. Both moved to `pairing.enter_pairing_mode`,
  which until now said `required: false` and nothing else while the
  procedures a reader needed sat one block up under the wrong heading.

- **Manual links on 177 of 199 device specs.** Every URL verified to resolve
  before it was committed; `scripts/check_links.py` re-checks them, and it
  now reports 822 of 886 links across the whole catalogue resolving, with the
  remainder blocked-not-dead (403 from hosts that refuse bots) and nothing
  genuinely gone.

  The `kind` tag is what makes them useful: `manual` for a product manual,
  `vendor_support` for a vendor's support article or app page, `standard`
  where the specification IS the documentation (IPP Everywhere, Matter), so a
  consumer can surface "the manual" instead of an undifferentiated list.

  Vendor-hosted wherever one exists — Bosch, Segway, Victron, Subaru's
  techinfo site, Fronius, Kwikset, Schlage, Reolink, Hikvision, TP-Link,
  Prusa, Spider Farmer, Tapplock, Ignis Pixel, Chemion, AdMore, Astral Hoops.
  Internet Archive where the vendor is gone or the host refuses automated
  requests: Anki, Smarter, Brava, June, Pebble, Nuki's reset article, the
  PeriPage and BIO-key manuals, an FCC filing for the Shining Mask.

  For hardware that genuinely has no manual — unbranded ODM LED controllers,
  the ELK-BLEDOM strip, iTag trackers, iDotMatrix panels, CoolLEDX signs —
  the entry says what it actually is: a community protocol write-up, a
  working driver, or the vendor's app-store listing, tagged `implementation`
  or `vendor_support` rather than dressed up as vendor documentation. Twenty-
  two specs still carry no such link, and for most of them the honest answer
  is that no vendor ever published one.

  Some links were already in the catalogue and simply had no `kind` — the
  Android adb docs, MotoScan's vendor pages, VentureHeat's guide, tiro.cc.
  Those were tagged in place rather than duplicated.


- **Manual links, with a `kind` field so a consumer can find them.** An owner
  holding abandoned hardware wants the manual, and once the vendor's site is
  gone that is the one thing they cannot find. `helpful_urls` entries now take
  an optional `kind` (`manual`, `vendor_support`, `teardown`,
  `protocol_writeup`, `implementation`, `forum`, `standard`, `video`,
  `other`), so an app can surface "the manual" instead of rendering an
  undifferentiated list. 54 specs carry one so far, every URL verified to
  resolve first — the schema's own rule is that a dead link is worse than no
  link.

  Where a site refuses automated requests or the vendor is gone, the link is
  to the Internet Archive: Anki's support site, Smarter's, Brava's, June's,
  Pebble's and Nuki's reset article resolve there and nowhere else we can
  check. For dead-vendor hardware an archive link is not a fallback, it is the
  only thing that will still resolve in five years.

- **`scripts/check_links.py`**, which is how those get verified and re-checked.
  Deliberately not in CI: it talks to the open internet, and a third-party site
  having a bad afternoon must not fail a spec PR. It separates *gone* (404 —
  replace it, and `--wayback` will look up a snapshot) from *blocked* (403 or a
  timeout from a site that is alive but refuses bots), so nobody deletes a good
  link to make the output green.

### Fixed

- **Sixteen dead `helpful_urls` across the catalogue**, found by the new
  checker on its first run — four delisted Play Store pages, a switched-off
  vendor OTA endpoint, a deleted discussion thread, and vendor documentation
  that had simply moved. Nine were repointed at a live equivalent or an
  archived snapshot; seven pointed at things that no longer exist in any form
  and were dropped. One of them, UBPM, had not died at all — it moved from
  GitHub to Codeberg.

- **Two specs linked the same URL twice** with different titles, a merge
  artefact rather than a second reference. Merged, with a convention test so
  it stays that way.


- **`device.pairing` — the layer the schema had no room for, on 115 specs.**
  A device that answers a scan and then refuses to talk is the most common
  first-contact failure in this registry, and until now nothing in the schema
  could say why. The only pairing fields were `setup.methods[].ble
  .pairing_required` and `pin_source`, reachable only from inside a
  provisioning method — which put them out of reach of the 111 BLE specs, the
  great majority of which have `setup.required: false` and no provisioning
  method to hang anything off. So the facts an implementer is actually blocked
  by survived as prose in research notes, or not at all.

  The new block answers, per device: whether a client must pair, how the
  pairing is authenticated (`security_mode`), whether the device *stores* the
  bond (`bonding` — a separate question, and the one that predicts the failure
  three weeks later), where a PIN comes from, who else may be holding the
  device (`exclusivity`, with the `recovery` line a consumer puts on screen),
  how to make the device pairable, and how to unpair without a factory reset.
  A convention test requires the block on every BLE spec, because "nothing
  pairs, connect and go" is the common answer and stating it is the point:
  silence reads one way to an implementer who assumes the best and the
  opposite way to one who assumes the worst.

  Nothing was invented to fill it. 106 of the 110 specs already asserted their
  pairing story somewhere in prose, so this is a structuring pass over facts
  that were present but unfindable — Mi Scale's "no pairing/bonding; any
  central can connect", Aranet4's firmware split where advertisements need
  nothing and GATT needs a passkey off the e-ink display, Omron's single
  overwriteable key slot where a second phone *replaces* the first, Ember's
  trap where the one protected characteristic makes BlueZ start SMP on its own
  and a headless host with no pairing agent then fails it and gets dropped.
  Six Wi-Fi, Zigbee and Z-Wave specs with real pairing gained one too: Hue's
  30-second link-button window, Lutron's CSR signed while the button is held,
  Roomba's password disclosed over TLS during a button window and only while
  no other client holds the robot.

- **`glyphs/` — instruction glyphs, tracked with Git LFS, referenced from
  specs.** Prose carries "hold for ten seconds" perfectly well. What it
  carries badly is *which* unlabelled button, on a device the reader is
  holding for the first time. Reset and pairing procedures, and any setup
  step, may now carry a `glyph` and an `indicator_glyph`; 10 drawings cover 59
  references. Six are generic gestures — hold a button, hold it *while power
  arrives*, press two at once, a recessed pinhole, an on-screen menu, an
  indicator that is flashing rather than steady — which is where most of the
  value is, since those recur across dozens of devices.

  Glyphs are advisory by construction: no field requires one, every step reads
  correctly without it, and a consumer that ships none loses only the picture.
  Paths are relative to `glyphs/` so a consumer vendoring this repo can rebase
  the set by prepending its own root. `scripts/validate_glyphs.py` enforces
  what the schema cannot — every reference resolves, every file is referenced,
  every file has a manifest entry with alt text and a clean-room attestation,
  and no glyph reaches outside itself with a script, a remote image or a font.

  Clean-room: glyphs are **drawn, never derived**. Vendor artwork is
  inadmissible in any processed form — not a manual crop, not a trace over a
  product photo, not a recoloured app asset — and `origin: original_drawing`
  is the only value the validator accepts. Reading a manual to learn where the
  button is remains research; tracing its diagram is not.

- **`$defs/physical_procedure`, shared by resets and pairing.** On most
  devices the reset and the pairing-mode entry are the same button held for
  different lengths of time, and describing them in two shapes is how one ends
  up without a `basis`. The reset procedure shape was hoisted unchanged and
  gained `press_count` (five presses is not a long hold, and a consumer draws
  a tally rather than a countdown) and `power_state` — whose `booting` value
  names the single most common reason a correct-looking reset does not take:
  the user holds the button on a running device.

- **New docs**: [Pairing, Bonding and Unpairing](docs/protocols/pairing.md)
  and [Instruction Glyphs](docs/contributing/glyphs.md), both in the nav. The
  "three things called setup" note is now four.

### Changed

- **Factory-reset data backfilled from 416 vendor manuals.** The reset
  *structure* has been good for a while; the data was thin — 66 specs said
  `applicable: unknown`, 85 carried no procedure at all, 130 were low
  confidence. Mining the manuals for 71 of those devices produced real,
  citable procedures for 23 of them: `unknown` is down to 53, specs with no
  procedure down to 62, and medium confidence up from 34 to 51. Every added
  procedure is `verified: false` with a `basis` naming the manual, because a
  vendor document and a bench run are not the same evidence.

  Some of what surfaced is the kind of thing that costs a person an afternoon.
  MikroTik's one button means three different things depending on which LED
  state you release on, and the third leaves a router that will not boot until
  something feeds it an OS. Fronius deactivates the Solar API by default after
  a factory reset on bundle 1.14.1 and up — reset the datalogger to fix
  something else and the local API this spec documents is simply gone, with a
  device that is plainly on the network and answers nothing. Victron's reset
  does not take unless the unit loses power within ten seconds. Omron's is the
  same two-button hold performed twice, with a flashing display between them
  as the checkpoint.

- **Four specs said a device has no factory reset when it has one.**
  `applicable: false` was being used to mean "resetting it clears nothing *we*
  store", which is a different claim — UniFi cameras, UniFi network gear,
  MikroTik boards, Matter devices and Tuya devices all reset perfectly well.
  The field is about the device. Corrected, with the "clears nothing of ours"
  point kept where it belongs, in `effect`.

- **ThermoPro's pairing block was wrong within an hour of being written**: the
  vendor manual documents a two-second hold of the F/C button to enter pairing
  status, which the block had said did not exist. Corrected from the manual.

### Fixed

- **The catalogue validates against its own schema again — 188/188.** `main`
  had been red: nineteen specs failed `validate_specs.py` and seventeen pytest
  guards failed. The fifty-spec expansion wave was written against the schema as
  it stood when its branch opened, and the spec-driven-controls work tightened
  three things underneath it, so the merge produced a catalogue that no longer
  satisfied its own rules with nothing re-running to say so. Sixteen specs
  carried a bespoke block at a top level that had since closed — their protocol
  facts were somewhere no reader would look for them — and three declared a
  `websocket:` block in the shape the first-class one replaced, so nothing could
  execute it. Each moved to where it belongs, verified by round-tripping every
  file: the content is byte-identical as data.

- **Thirteen `GET /` endpoints hedged "placeholder" in prose while leaving
  `status` off**, which by the schema's own rule reads as active and usable —
  the opposite of what the prose said.

- **bambu-lab-lan's four MQTT commands named no topic.** On MQTT the topic IS
  the address, so they had nowhere to publish. They address
  `device/{serial}/request`, with the serial declared `credential:serial` — it
  is read off the touchscreen beside the Access Code, which the credentials
  block now records.

- **euc-wheellog-ble carried a `ble_scan` method with an empty matcher.** The
  spec already explained why nothing can match: the BLE module is generic and
  the brand is only known from the first notification packets, which is a scan's
  output and not its input. That is `discovery.none`, and it says so now.

- Five sensors spelled degrees `°C`/`°F` where the unit vocabulary is `C`/`F`;
  four reference specs claimed a `model` where a standard states `coverage`.

### Added

- **A documented vocabulary for `entities[].commands` role names**, per
  platform, pytest-enforced — the same shape as `entities[].key` and
  `category`, and for the same reason: a list rather than a schema enum keeps
  growth additive and never hard-fails a strict parser.

  The key was declared as a bare `{"type": "object"}`, so any key validated,
  while every consumer matches a closed set of role names and passes over the
  rest without a word. A binding outside that set therefore reads as wired,
  resolves nothing, and produces no error, no warning and no missing-control
  note — the entity resolved its OTHER roles, so nothing reports it. Eighteen
  bindings across seven specs had drifted out that way, found by a consumer
  holding its resolver's table against this catalogue; the catalogue could not
  have found them itself.

  Four specs were wrong and are fixed: openevse's amp setpoint bound `turn_on`
  (a fixed role, on a `number`); yeelight-cube-lamp spelled its colour roles
  after the commands they name rather than after the vocabulary, so the lamp
  offered power and brightness and nothing else; a name badge bound `set_text`
  to the chunk write of a bitmap upload; and ember-mug's two selects have one
  parameterless command per option, a shape no role describes — those bindings
  moved into notes that state the gap, since it is a schema question and not a
  per-device one. Two role groups the catalogue was already using are declared
  rather than removed: `set_color_temperature` on a light, and power plus
  `set_hvac_mode`/`set_fan_mode` on climate.

- **govee-h5075's `request_history` states its nine pad bytes and its trailing
  checksum in the template**, rather than leaving them to `fixed_length`. A
  consumer that pads a short frame pads at the END, which would bury the
  checksum at byte 10 and leave byte 19 zero; `packet_layout` has always said
  where they go, and the template now says it in the form an encoder reads.

- **Denon AVR-S720W** (`denon-avr-s720w`) — a 2016 KnOS-generation Denon
  receiver, and the registry's first AV receiver. Four surfaces on one
  address: the undocumented `/goform/` HTTP API on port 80, the
  vendor-published ASCII control protocol on port 23, a UPnP MediaRenderer,
  and AirPlay 1 + Spotify Connect sinks. The two control routes carry the
  *same* command vocabulary — `GET /goform/formiPhoneAppDirect.xml?PWON` and
  `PWON\r` on port 23 are one command — so every entity binds over HTTP and a
  consumer that cannot hold a socket loses only the state push. There is no
  authentication anywhere on the local surface; reachability *is* the access
  model, and the spec says so rather than implying a credential protects it.

  Discovery is the hard half, because everything the receiver announces is a
  generic standard (`_http._tcp`, `_airplay._tcp`, `_raop._tcp`,
  `_spotify-connect._tcp`; SSDP `MediaRenderer:1`). Three vendor-shaped
  details do the identifying instead, all three observed on live hardware: the
  SSDP `SERVER` header reads `KnOS/3.2 UPnP/1.0 DMP/3.5` and `KnOS/` is D&M's
  firmware platform; the UDN's node field is the MAC, so a UDN ending in
  twelve hex digits starting `0005cd` is a D&M device (a vendor signal and the
  stable identity — but not a join key against the AirPlay `deviceid`, since a
  receiver has two MACs and the records may carry different ones); and the
  Spotify Connect
  `cpath` is `/goform/spotifyConfig`, putting D&M's own web-API namespace in a
  TXT record. `device.testing` is `untested`/`capture-verified` accordingly —
  the discovery half is quoted from a contributed live scan, the control half
  is graded `reported` from Denon's control-protocol documents and from
  denonavr and the openHAB denonmarantz binding.

  The traps are written down where a consumer will hit them. Volume is
  expressed two ways on two routes that both work — signed dB in the status
  documents and on `formiPhoneAppVolume.xml`, an offset integer on the ASCII
  route, differing by 80 (`dB = MV - 80`), so `-20.0` is `MV60` and sending
  `MV20` instead lands 40 dB quiet. -40 dB is the one level where the two
  encodings share their digits, so it is the one value a round-trip test must
  not use; the spec says so where the conversion is defined. At minimum
  the receiver reports the literal string `--` rather than a number;
  `VolumeDisplay: Absolute` changes only the front panel; mute reads lower
  case and writes upper case; surround selection is a *request* the receiver
  may substitute and report back with no error; port 23 accepts one client
  and holding it locks out the vendor app; and the whole LAN surface is
  powered down in standby unless **Setup > Network > Network Control** is
  "Always On", with no documented Wake-on-LAN path. Also recorded is what is
  *absent*, so a probe that finds nothing is not read as a fault: no HEOS
  Built-in and therefore a closed TCP 1255 (HEOS arrived with the 2018
  AVR-S750H), AirPlay 1 only with no `pk` record, and a single zone.

  The WiFi discovery guide gains a section on this shape of device — one
  that offers no vendor search target at all — since it generalises past
  Denon: identify on the M-SEARCH *reply* rather than the query, using the
  `SERVER` header, the UDN's node field (very often the MAC, so an OUI lookup
  names the vendor with no HTTP request at all), and TXT records belonging to
  third-party protocols, which routinely leak the vendor's own namespace.

  The TXT-record signals are declared machine-readably, not just narrated:
  the spec claims `_spotify-connect._tcp` with an `mdns_txt_match` on
  `cpath = /goform/spotifyConfig`, and its AirPlay/RAOP discovery methods
  carry `txt_match` conditions (`deviceid` prefix `00:05:CD`, `am` prefix
  `AVR`) — the platform-service-type contract the ESPHome fix established,
  applied at authoring time. The advertised-but-unmatchable `_http._tcp`
  record stays in the evidence and out of the methods, since with no TXT
  data to narrow it a method there would claim every web server on the
  link. Only the `KnOS/` SERVER header remains prose, because the schema
  has no SSDP-reply matcher slot yet.
- **`commands[].path_fallback` and `entities[].state_topic_fallback`**
  ([P15](docs/contributing/spec-evolution.md#p15)): a second address for the
  same invocation or reading, for a family whose firmware generations name
  entities differently — the HTTP siblings of `fallback_characteristic` and of
  `state_mapping`'s `<role>_fallback`. Try `path`, and fall back only on an
  unambiguous 404, never a timeout and never a blind second send; a door that
  opens twice because the first request was slow is worse than the 404 the key
  exists to survive. `ratgdo` carries the legacy ESPHome object_id paths this
  way, so boards on firmware older than 2026.1 stay drivable from the file
  rather than only from its prose.

- **ESPHome is a platform, not a garage door.** `_esphomelib._tcp` is the
  service type of the ESPHome *firmware*, and `ratgdo` was the only spec
  claiming it — so a consumer resolving a service type to a spec labelled every
  ESPHome node on the LAN a garage-door opener, complete with `/cover/door`
  controls for entities those nodes do not have. Three changes fix the class of
  bug, not just this instance ([P14](docs/contributing/spec-evolution.md#p14)):

  - **Schema**: `$defs/mdns_txt_match` plus `identification.mdns_txt_match` and
    `discovery.methods[].mdns.txt_match` — ANDed conditions on TXT records
    (`exact`/`prefix`/`contains`/`regex`/`present`/`absent`) that narrow a
    platform service type to one product — and
    `discovery.methods[].mdns.platform_fallback`, which marks the one spec per
    service type that is *meant* to catch everything no matcher claimed.
    Additive: a consumer reading only `mdns_service_type` is unchanged.
  - **`esphome-device`** (new spec): the ESPHome platform itself, as the
    fallback. It deliberately declares no `entities` — it cannot know what a
    node has — and instead documents how to ask: `GET /events` emits one
    `state` event per entity on connect (the enumeration path; there is no
    list-entities URL), the REST grammar `/<domain>/<entity>[/<action>]` with
    the sub-device forms, the native API's framing (`0x00` plaintext, `0x01`
    Noise `NNpsk0_25519_ChaChaPoly_SHA256`, prologue `NoiseAPIInit`), the full
    mDNS TXT set a node publishes, and ESPHome's `web_server`/`captive_portal`
    provisioning and factory-reset paths.
  The catch-all flag sits on the `_esphomelib._tcp` method only: the spec's
  auxiliary `_http._tcp` method (for API-less builds, matched on ESPHome's
  `config_hash` TXT key) is narrowed and nothing else, because being the
  fallback for a service type ESPHome does not own would rebuild the same bug
  with printers in it. `esphome-device` is `integration: identify_only` rather
  than `supported`, which is what the field actually asks: with no static
  entities and an optional HTTP surface, what a consumer does today is name the
  node and hand the user to its web UI. It flips to `supported`, unchanged
  otherwise, once a consumer implements runtime enumeration.

  - **`ratgdo`**: now matches `project_name` prefix `ratgdo.` in both blocks
    (every published board config sets `ratgdo.<board>`), so it claims its own
    hardware and nothing else. Konnected's blaQ ships its own build whose
    project_name has not been observed here, and is no longer claimed by
    implication.

- Stateful **Power** `switch` entities on seven TV specs, landing the spec
  half of [Spec Evolution P13](docs/contributing/spec-evolution.md#p13):
  discrete `turn_on`/`turn_off` bindings where the hardware honestly has
  them (`roku-ecp`, `sony-bravia`, `vizio-smartcast`, `philips-jointspace`;
  `lg-webos` off-only; `samsung-tizen-tv` off-only, because its standby
  network stack being down makes the one KEY_POWER toggle discrete-off in
  practice), and the new **`toggle`** role — a command declared to *flip*
  power, which a consumer must not send without establishing state first —
  where a flip is all the set offers (`sony-bravia`, `vizio-smartcast`,
  `philips-jointspace` as alternates; `hisense-vidaa` as the only binding,
  gated on the `state_topic` it declares). `panasonic-viera` and
  `android-tv-remote` are deliberately excluded on the same test:
  toggle-only, reachable in network standby, and no readable state a
  binding can name — the set a bulk off could turn on. Android TV does push
  `remote_start { started }`, and it is surfaced as a Power State
  `binary_sensor`, but it arrives over the session rather than a pollable
  endpoint, so no `state_*` field can point at it and nothing ties the
  sensor to a switch. The remote `button` entities keep the key, renamed
  `Power Key` where a `Power` switch now shares the file — two controls
  with one name are indistinguishable to a consumer that keys on the name.

- `set_power_standby` on `philips-jointspace`: the `/powerstate` resource
  written instead of read — documented under `http_endpoints` all along,
  now invocable as a command. A second discrete off for v6 sets that answer
  powerstate but do not honour the PowerOff key, and an explicit state
  request rather than a keypress. Narrower than the key route rather than a
  fallback for it: older sets have no powerstate resource at all, which is
  why the Power switch still binds `turn_off` to the key and leans on the
  universally-accepted Standby key as its state-gated `toggle`.

- **Final acquisition sweep (2026-08-19).** The APKs that failed in the
  2026-08-12 wave were retried through working mirror flows: Omron Connect
  JP acquired via Aptoide (the 2026-08-12 failures traced to a wrong
  package name), Lutron's current app (`com.lutron.mmw`) — yielded LEAP
  `GoToDimmedLevel`/`GoToSwitchedLevel` corrections (no plain `GoToLevel`
  exists in the vendor enum) and the full LAP `/pair` CSR-signing
  exchange, Wemo v1.30.2 (smartsetup/remoteaccess services mapped), Hue
  v5.73.0 (spec confirmed, no changes), SensorPush's legacy package
  (model table incl. a new Aqua water sensor, factory-recovery service),
  and Inkbird's current `engbird` app (advertisement bytes 4-6 decoded,
  fff1/fff6/fff8/fff9 and the PhyPlus OTA path added). iBBT Go and the
  Vizio SmartCast app are delisted everywhere and unacquirable (their
  specs rest on stronger community sources anyway). SPOTLED firmware is
  confirmed unrecoverable — the Wayback Machine never crawled the host.
  An HA/ESPHome reference sweep linked ~80 specs to their real
  integrations (core, HACS, ESPHome, Theengs); the ~43 without any are
  verified to genuinely have none. `ember-mug` now records that the
  advertised company ID varies by unit — 0x03C1 (Ember's assigned ID) or
  0xFFFF (measured on a Mug 2) — matching python-ember-mug's fallback.

- **Seven more specs from the expansion wave (2026-08-19).**
  `brother-ql-1110nwb` (P-touch raster language over TCP 9100 / BT Classic
  SPP — no BLE GATT; status via `ESC i S` 32-byte reply), `flowtoys-props`
  (props speak proprietary nRF24 RF, not BLE; the FlowtoysConnect bridge
  exposes BLE Nordic UART + OSC/UDP — Flowtoys-commissioned open-source
  firmware exists), `limitlessled-milight-bridge` (live-probed on the
  project LAN: legacy v3–v5 HF-LPB130 bridge, 3-byte command frames on
  UDP 8899), `enphase-iqbattery-ble` (Encharge/Enpower BLE = stock Digi
  XBee 3 BLE service, SRP-6a unlock with factory-default password,
  user-data-relay frames + EnsObjMdlMessage object model),
  `cat-printer-mxw01` (AE30 service, new 0x22 0x21/CRC-8 framing,
  cross-checked against three independent implementations),
  `xiaomi-mi-scale-s400` (encrypted MiBeacon obj 0x6E16 bit layout +
  mible-login GATT path), `veryfit-2-fitness-band` (Veryfit 2.0/ID107
  0x0AF0 protocol promoted from the m6-fitness-band appendix).
  `chamberlain-garage-opener-secplus` gained a verified-live note on the
  MYQ-G0401 Smart Garage Control hub found on the project LAN
  (unauthenticated `/jabout` identity endpoint).

- **Five more specs from the second acquisition wave (2026-08-19).**
  `qh-happylighting-led-strips` (Triones/QHM car-LED family, FFD5/FFD9 +
  legacy FFE0 layouts, all command frames), `tuya-bt-soil-tester`
  (zwjcy category, encrypted GATT 0xFD50, SGS01BTHome reflash path),
  `zigbee-soil-tester` (Tuya TS0601 soil family — five DP-map fingerprint
  groups; pairs to any coordinator, no Tuya hub needed),
  `vevor-vt256-thermal-imager` (Hti HT-W01 rebadge; RTSP + 0xFB-framed
  TCP command channel fully mapped with 14 byte-exact example frames),
  `ipixel-color-led-panel` (TIRO/Heaton FA02 family covering the
  JTPD-03-011 and HCZ-001/002 reseller SKUs; PNG/GIF upload framing).
  `jlx-laser-distance-meter` was re-verified against five sibling OEM app
  builds (Precaster attribution corrected, errorN/Zbleoff behaviors, a
  possible 0xDB-checksum firmware variant flagged). Firmware harvesting:
  11 Heaton/TIRO OTA images captured via the unauthenticated
  getFirmwareInfo API, 4 Yeelight images (ble1 + gingko), and the JieLi
  `*_ota_mi.bin` obfuscation was fully reversed (fixed 256-byte
  substitution; deobfuscated iDotMatrix images verify with intact GIF89a
  and font tables) — artifacts and hashes in `~/research`, per clean-room
  rules nothing vendor-owned is committed here.

- **Ten new device specs (2026-08-19), all from fresh APK/firmware
  acquisition and static analysis.** BLE: `beurer-po60-pulse-oximeter`
  (custom FF12 service, 3-command protocol, 24-byte history records),
  `beurer-series800-blood-pressure` (BM92/"PREMIUM800" — standard Blood
  Pressure Profile with Beurer's big-endian-SFLOAT quirk),
  `hyperice-hypervolt-plus` (MAC+seed password handshake through a fixed
  256-entry S-box; covers the whole legacy HV/HV2/Vyper family),
  `biokey-touchlock-fingerprint-lock` (no cloud exists at all; timestamp
  "rolling password"; 20-byte frame opcode table), `safetech-smart-padlock`
  (defunct vendor; cleartext 4-byte password, unlock = write 0x01 to
  0xFFD9; full FFD0/FFF0/FFE0 service map incl. RFID share codes),
  `led-helmet-display` (TIRO/Heaton JieLi family, FA02 command channel,
  JieLi AE00 OTA; firmware TR2306R009-2.ufw captured from the vendor's
  live firmware API). Wi-Fi: `yeelight-cube-lamp` (vendor LAN protocol +
  Matter, cube pixel commands marked community-sourced),
  `tuya-wifi-gas-sensor` (TuyaMCU rqbj family, DP table, LAN 6668
  framing), `june-oven` (cloud-only, no local surface; SRP-6a pairing,
  message-code tables, OTA service mapped; **all June cloud services
  retire 2026-09-22** — pairing-material export documented as the top
  owner action), `brava-oven` (cloud-only; DeviceNet socket.io protocol
  recovered; vendor ceased operations 2026-03-06, DNS-redirect rescue
  path documented, gated on oven-side TLS pinning).

- **Keeping Devices Alive guide** (`docs/keeping-devices-alive.md`) — a
  per-device playbook for keeping the fleet working without vendor clouds:
  local-API devices and their HA integrations, cloud-redirection targets
  (concrete hostnames per device), replacement firmware (bbs-fw, TSDZ2
  OSF, ATC, WireOS, ratgdo, badgemagic), BLE-only options (ESPHome
  proxies, Theengs, ble_monitor), and an honest dead-end list.

- **Artifact re-mining wave (2026-08-18).** Eight specs re-audited against
  their already-downloaded jadx/firmware artifacts to close long-standing
  `unknown`/`TBD` markers. Highlights: `admore-light-bar` — the bundled DFU
  package decodes as nrfutil Secure DFU (ECDSA-signed init packet,
  SoftDevice S132 v7.0.1), pinning the SoC to nRF52832 and ending hopes of
  self-authored firmware. `kwikset-kevo` — Lock Information Certificate TLV
  field map recovered (`0xB4` battery, `0xB5` lock state incl. jammed
  states), the advertisement trailing counter identified as a state-change
  sequence number, and time sync shown to be cloud-mediated (a real
  dead-cloud consequence). `kingsmith-walkingpad` — KS Fit app decompiled;
  found the Xiaomi MIOT alternate ecosystem (`ksmb.walkingpad.v1` et al. on
  the public MIOT registry → python-miio / HA Xiaomi MIOT path for Wi-Fi
  models) plus an 83-model prefix/max-speed table. `urevo-walking-pad` —
  BluePack B frame layout and CRC-16/CCITT coverage fully recovered from
  the Dart AOT snapshot, `ur_get_controller_version` command added, full
  response dispatch table mapped, and two hardcoded plain-HTTP cloud IPs
  recorded. `magic-display` — command table byte-verified against the app's
  own `Agreement` class (MODE/LIGHTON/SCHD/SMVEW/…), unencrypted Quintic
  OTA service documented, `cloud`/`local_access` blocks added (backend is
  app-side only; nothing breaks when it dies). `iledcolor-led-panel` —
  playlist opcodes `0x03`/`0x07`/`0x08`, password set/change layout, A952
  chunk framing and A953 status-code table pinned, advertisement offsets
  fixed incl. the old-protocol screen-type exception. `chef-iq-sense` —
  Wi-Fi provisioning payloads shown to be JSON over UTF-8 string
  characteristics, session TLV attributes 52–92 added, hardware table
  corrected to ESP32-WROVER-E, OTA metadata API and MQTT `ota` topic
  documented. `motool-slacker` — command bytes proven unrecoverable
  statically (ARM32-only Dart AOT, no relocation entries; documented why),
  a speculative notification-relay claim corrected, vendor-cloud liveness
  checked (app-side Firebase only, device has no cloud dependency).
  Remaining gaps on all eight are hardware-capture-only and say so.

- **Rabbit Air verified against hardware (2026-08-15).** The BLE
  provisioning flow in `rabbit-air-purifier` was replayed end-to-end on a
  real MinusA2 gen2 (Wi-Fi module mcu 2.2.8): cleartext cmd 255/4/7/0/1,
  cmd 5 type 4 (client-generated user key), cmd 2 — then encrypted
  cmd 9/255/0/4 over both UDP 9009 and BLE under the pushed key. The spec
  flips to `testing.status: verified` / setup `confidence: high`, the BLE
  method to `verified: true`. Hardware corrected two decompile readings:
  the command characteristic's server-to-client leg is ATT **indications**
  (properties 0x28, CCCD default-on), not notifications; and setup-command
  failures DO surface as `{"id":…,"error":true}` (seen re-sending cmd 1/2
  after setup). New facts recorded: `security: 3` = WPA2-PSK in cmd 0/1;
  cmd 7 replies `{mode, setup}`; cmd 0 lists one entry per BSSID and its
  `ip` field tracks join progress (the verified join took ~4 minutes);
  cmd 255's `mac` is the WI-FI MAC, which differed from the BT MAC in the
  last octet; a unit provisioned without the cloud flow has no Thing ID
  (`name: ""`) and falls back to mDNS hostname `RabbitAir-<WIFI MAC>` with
  TXT `id=<MAC>`; a keyed unit outside setup mode answers no cleartext
  command and intermittently rejects writes with ATT error 0x87.

- `commands:` blocks for seven specs whose entity role maps named no command
  — `ratgdo`, `wled-controller`, `lifx-z`, `divoom-pixoo`,
  `frigidaire-window-ac`, `frigidaire-portable-ac` and (by removal)
  `rachio-controller`. A role map "carries a name, not a payload", as the
  `commands` key has always said, but these carried request prose
  (`'POST /cover/door/open'`), a protocol message type (`'SetPower'`), an
  attribute name (`'targetTemperatureC'`) or an MQTT topic — none of which any
  consumer can resolve, and none of which the schema rejects. 46 bindings now
  name real commands. Two specs are deliberately left: see #41.

- `auto: crc16_modbus`, for MODBUS-RTU framing (reflected polynomial 0xA001,
  init 0xFFFF, no final xor). Two bytes wide, so the parameter declares
  `type: uint16` and MODBUS's low-byte-first convention comes from this
  schema's default `endianness` rather than from the role. `bluetti-power-
  station` declared the CRC on all three of its commands as an ordinary
  parameter, which asked a caller for a value it has no way to produce;
  they now carry the role with `checksum_start: 0`, the address byte being
  covered.

- `auto: xor_checksum`, a fourth encoder-filled parameter role. `auto:
  checksum` is an additive sum8 salted by `checksum_xor`; the Govee 20-byte
  frames end in an XOR fold over bytes 0-18 instead (`checksum_start: 0`) —
  the same shape, a different reduction, and no way to say so. Without a term
  for it a spec has to declare the byte as an ordinary parameter, which makes
  a generic UI render a checksum control and makes the command unsendable
  without a value the caller cannot know. Deliberately a distinct `auto`
  VALUE rather than a modifier key beside `checksum`: consumers ignore
  unknown keys by design, so a `checksum_op: xor` would be read as plain
  additive and emit a byte the device silently drops, from a spec that
  validates. An unrecognised `auto` value cannot be misread as a mode the
  reader knows. `checksum_xor` stays additive-only for the same reason.

- Eight smart-TV local-control specs: `android-tv-remote` (Remote Protocol
  v2 protobuf-over-TLS, plus Fire TV ADB variant), `hisense-vidaa` (MQTT
  over TLS), `lg-webos` (WebSocket SSAP), `panasonic-viera` (plain SOAP,
  fits the reference app's transport today), `philips-jointspace` (HTTP
  JSON on 1925/1926), `samsung-tizen-tv` (WebSocket `ms.remote.control`,
  plus the pre-2016 TCP 55000 legacy protocol), `sony-bravia` (IRCC SOAP +
  JSON REST), and `vizio-smartcast` (HTTPS with PIN-paired AUTH token).
  Each records its transport gap against the reference app's
  GET/POST-empty-body HTTP and header-less SOAP transports rather than
  inventing commands that could not work on a real TV.

- A `text` entity platform (schema enum + `roku-ecp` `Keyboard` entity):
  text entry into whatever field the device has focused, binding a valued
  `submit` role that takes the one character being typed (Roku's
  `Lit_{char}` key form — the wire carries no string type) plus a fixed
  `press` role for the backspace key. Like a button it names no state
  source: the device never reports what its focused field holds.

- Hub children and paired credentials (P12), building on the `method` that
  Roku's remote just added to `commands`: two new parameter `source` schemes
  and one entity key. `credential:<name>` names a per-device secret the
  client stored at pairing; `instance:<key>` names the id of the child a hub
  command currently addresses; both inherit the `source` contract that a
  renderer holding no value must fail the send visibly, because an unpaired
  client quietly issuing requests is the bug the contract exists to prevent.
  `entities[].instances` declares an entity a template stamped out per child:
  the `state_command` reply is a JSON object keyed by child id, enumeration
  and every child's state in one request, and `state_mapping` paths resolve
  inside each child's object. The `method`/`path` pair the Roku work
  introduced now also carries the Hue GET-and-PUT-on-one-resource case in its
  note. A `headers:` vocabulary (CLIP v2 moves the credential into a header)
  is deliberately deferred and flagged in the proposal
- The Hue Bridge spec now walks as well as talks: a `commands:` block
  (`create_user` pairing plus `light_turn_on` / `light_turn_off` /
  `light_set_brightness`, each with its rendered `example_body`), an
  instanced `Hue Light` entity bound to the one `GET …/lights` call that
  enumerates and reads every child at once, `payload_formats.V1Envelope`
  capturing the v1 array envelope and the three error types a client must
  know (101 keep-polling, 1 re-pair, 201 carry-`on:true`), example request
  and response bodies on the Bridge Config / Create User / Lights / Set
  Light State endpoints, and the TLS facts a client cannot proceed without —
  per-device leaf whose CN is the lowercase bridgeid, signed by Signify's
  private `root-bridge` CA, so the correct verification is CN-check plus
  trust-on-first-use pinning keyed by bridgeid, never a public-chain check
  and never an HTTP fallback on pin failure. `scripts/test_hue_spec.py`
  transcribes pairing, rendering, typed substitution (`bri` renders as a
  JSON number), child enumeration and the bridgeid-is-the-MAC-in-EUI-64
  rule from the YAML alone, stdlib only, and diffs them against the spec's
  own examples — the same keep-it-honest bar `test_wemo_spec.py` set for
  SOAP. Brightness is 1–254 with `"on": true` riding along, write replies
  are per-attribute acknowledgements so read-back is mandatory, and the
  YAML spells the `"on"` key quoted because unquoted `on` is a boolean in
  YAML 1.1
- `lifx-z` now documents its LAN control surface byte-for-byte, so the LIFX
  binary UDP protocol is implementable from the spec alone. A top-level
  `payload_formats` block gives the 36-byte header (with the `0x1400`/`0x3400`
  protocol constants and the `source` id spelled out), the HSBK colour, and the
  `SetColor`/`SetPower`/`GetService`/`SetColorZones`/`State`/`StateMultiZone`
  messages as field tables plus full example datagrams; `scripts/test_lifx_spec.py`
  transcribes each message from those field tables and the
  `lifx_lan_protocol.message_types` numbers and checks it reproduces the example,
  the same bar `test_wemo_spec.py` holds the Wemo surface to. `identification`
  gains an `ssdp_search_targets: ["lifx:udp"]` token — the synthetic target a
  client emits after a UDP `GetService` broadcast confirms a LIFX device, so a
  positive LAN probe is a vendor-specific (non-shared) match rather than the
  "possible" a shared `_hap._tcp` sighting earns, which is the discovery path the
  Matter caveat needs. Adds the missing `targets/lifx-z.md`. The control messages
  and the legacy SoftAP onboarding remain `verified: false` — they are documented
  and transcription-checked, but not yet replayed against hardware.
- `tplink-kasa-smart-plug` documents the Kasa-era TP-Link local protocol
  (HS100/HS110 and the same-protocol HS103/HS105, KP105/KP115): JSON over a raw
  TCP socket on port 9999, obfuscated by a trivial XOR-autokey cipher (initial
  key `0xAB`) with 4-byte big-endian length framing and no authentication,
  discovered by a UDP broadcast of the encoded `get_sysinfo` to
  `255.255.255.255:9999`. The outlet is a `switch`/`outlet` entity whose
  `turn_on`/`turn_off` bind `set_relay_state` commands and whose state polls
  `get_sysinfo`'s `relay_state` — the same control shape as the Wemo plug over
  a new transport. This needed a new command `transport` value, `tcp-json`
  (added to `schema.json`), and a `body` field for the JSON an invocation IS —
  what `arguments` is to SOAP and `path` is to HTTP. The cipher and the
  discovery/command byte vectors are reproduced from the YAML alone by
  `scripts/test_kasa_spec.py` (the sibling of `test_wemo_spec.py` and
  `test_roku_spec.py`); the get_sysinfo vector matches the canonical
  softScheck / python-kasa datagram. `manufacturer_status: active` because
  TP-Link is alive — what is endangered is this local protocol, which newer
  firmware (HS100 hw v4 fw 1.1.0+) and the KLAP/Tapo line have retired. Power
  strips (HS300/KP303/EP40, which address per-outlet `children`) are noted as a
  separate future spec
- `airthings-wave-family` binds temperature and humidity to each model's
  combined packet (Wave Gen 2 `b42e4dcc`, Wave Plus `b42e2a68`, Wave Mini
  `b42e3b98`). The SIG characteristics (2A6E/2A6F) are app-derived and
  unobserved in either hardware capture, while the combined packet is what
  the vendor app reads and is capture-verified — so a unit that never
  exposes the SIG characteristics previously showed radon and battery but
  no temperature or humidity. The SIG bindings are now scoped
  (`variants: Wave (Gen 1), View Plus` — the models with no decodable
  combined packet), so every variant resolves exactly one binding per
  reading under the schema's declared variant model rather than by an
  implicit first-match rule; the combined bindings are also listed first
  for characteristic-keyed consumers meeting hardware that exposes both
  interfaces. Also new: `Ambient Light` on all three combined packets (raw
  0-255 counts, deliberately no `illuminance` class since the counts are
  not lux — the field is capture-verified on Wave Gen 2), and Gen 1's
  dedicated 1-hour radon characteristic (`b42e06dc`) bound as
  `Radon 1h Average`, its third documented radon reading and the
  fastest-moving of them. Variant `sensors` lists gain `light` accordingly
- `airthings-wave-family` surfaces every sensor each model actually has, not
  just the six readings the entity list happened to name. The Wave Plus
  combined characteristic (`b42e2a68`) now carries the shared 20-byte layout
  as a machine-readable `format:` block — the layout was already documented,
  but only as prose pointing at the Wave Gen 2 declaration, and consumers
  resolve byte layouts by characteristic UUID, so every Wave Plus combined
  reading was undecodable. The Wave Mini combined characteristic
  (`b42e3b98`) gains its format too, taken from the decode functions of the
  two vendor-published readers the spec already cited for its UUID
  (wavemini-reader, airthings-ble; MEDIUM confidence, note the centikelvin
  temperature). On top of those: CO₂, VOC and Dew Point entities for Wave
  Plus, VOC and Pressure entities for Wave Mini, and radon entities for Wave
  Gen 2 and Wave Plus bound to their combined packets — the dedicated radon
  characteristics live on the Gen 1 service only, so a Gen 2 or Plus unit
  previously matched no radon binding at all. One logical reading appears
  once per variant-specific binding (same name, disjoint `variants`),
  which a characteristic-keyed consumer resolves to exactly one per unit
- Roku ECP: a channel launcher. The `Channel` select's options are whatever
  the device says it has installed — `options_source` fetches
  `/query/apps`, `state_source` reads the current channel from
  `/query/active-app` (which carries no id on the home screen: that reads
  as nothing selected, not an error), and selecting an option launches it
  via `POST /launch/{app_id}`. Both queries stay open when "Control by
  mobile apps" is disabled, so the list loads even on a TV refusing every
  keypress. The two endpoint entries gain worked response examples, and
  `test_roku_spec.py` runs the source contract against them
- `options_source` / `state_source` on `select` entities — where a select
  gets options the spec cannot enumerate because they live on the device,
  and which of them is current. A deliberately tiny XML contract: the named
  `http_endpoints` entry is the request; every element with the item's
  local name is one entry; the named attribute is the raw value; the
  element text is the label. A select carrying `options_source` needs no
  static options table and no state binding to be offered — the options are
  its surface
- Roku ECP: the remote as a control surface. A `commands` block names one
  `transport: http` invocation per remote key — power, D-pad and navigation,
  playback transport, volume, live-TV channels, and TV input switching — and
  `entities` declares each as a `button` in remote-layout order, covering
  every key the official Roku app's remote sends over ECP. The previous
  `select` entity bound a path string no command declared, so nothing could
  resolve it; the buttons are the resolvable one-command-per-option form.
  An `ecp_common` block records the whole transport (empty POST body, the
  Lit_ percent-encoding rule, the OS 14.1 "Control by mobile apps" 403), the
  endpoint catalogue gains keydown/keyup, icon, tv-channels,
  tv-active-channel and install, and `openness` cites the official ECP
  documentation the vocabulary is transcribed from. `scripts/test_roku_spec.py`
  renders every button from the YAML alone and diffs it against the
  documented key list, including the app-parity claim itself
- `button` entity platform — a momentary action with no state to read back.
  Binds exactly one role, `press`, whose command must have no caller-supplied
  blanks, and is the one platform excused from naming a state source:
  statelessness is the honest description of a keypress. Added for the Roku
  remote; the enum note says which consumer it is kept aligned with
- `method` on spec `commands` — the HTTP method of a `transport: http`
  command, stated on the command itself so a consumer can send it without
  joining two blocks by name. Roku's whole control surface addresses by
  method and path; the SOAP commands that resolve their address by service
  URN never state it
- `status` on `http_endpoints` entries (`active` | `sunset` | `unverified`) —
  Roku's `/search/browse` has carried `status: "sunset"` since the OS 12.0
  removal notice and SmartThings' port-8081 root carried `"unverified"`, both
  into a key the schema did not declare. Declared, so a consumer can filter
  on lifecycle as data rather than parse SUNSET out of prose
- `endianness` on BLE characteristic `format` fields — same key, same
  `little`/`big` enum and same `little` default as a bus message field, which
  is where it was already declared. Six BLE fields across `xiaomi-miflora` and
  `pax-vape` had been stating it into a key nothing defined: the schema is
  permissive so it validated, and every parser dropped it. Harmless only
  because all six say `little`, which is what the decoders assume; a `big`
  field would have decoded byte-swapped with nothing to catch it, since a
  big-endian `0x0100` reads as 1 rather than 256 and both are plausible sensor
  readings. `scripts/test_device_specs.py` now pins the two declarations to
  each other so they cannot drift apart again
- Command-level `locate` (`sound` | `flash` | `both`) — declares that a
  command's whole effect is to make the device noticeable so a user can find
  it, and by which modality. It is the spec-command analogue of the SIG
  Immediate Alert service (0x1802) for the many devices that implement the
  same idea with a vendor opcode. Without it a client has only the command's
  name to go on, and the names in this catalogue do not support that: across
  350 BLE commands, `play_effect`, `set_mode`, `identify` and `set_volume_low`
  all read as locators and none is one, while `flash_firmware` reads as one
  and must never be one tap away. Declared on the two commands that qualify
  (`m6-fitness-band` `find_me`, `xiaomi-miflora` `blink_led`). The schema
  forbids `locate` on an `advanced` command in both directions — a locator is
  offered without confirmation, so it cannot also be a command a user needs
  protecting from
- `features[].session_open` and `features[].channel_tag` on an `image_upload`
  — the ordered commands a client sends before the first frame, named from the
  spec's own `commands` so their bytes stay in the command templates and only
  the choreography lives here, and the framing channel tag that flow writes
  under when the bulk characteristic cannot state one because its tag varies
  per transfer. This is the part of an upload a handler cannot derive:
  fragmentation and chunk sizing are properties `framing` already states, but
  which commands open a session is device knowledge. SmartDawn's is
  `[ui_end_sync, doodle_start]` writing under TUTU_RESTORE (4), and the wrong
  opener (`M_DEV_START`) blanks the canvas rather than failing — so a consumer
  that hardcodes the names cannot be pointed at a sibling device on the same
  platform without a code change. SmartDawn's BIN channel also states its
  200-byte `framing.max_chunk_size`, which was documented in prose only
- Command and parameter keys the catalogue was already using with nothing
  declaring them — several of them load-bearing. On a command: `setting_id`
  (which the mobile parser reads), `protocol_id` / `command_id` / `ui_id` /
  `ui_id_range` / `ui_id_min` (the framing-scheme selectors), `fixed_length`,
  `packet_layout` and `observed`. On a parameter: `default` (89 uses, and the
  thing that lets a control send only the parameter it owns), `allowed` /
  `labels` (which a consumer turns into a picker instead of a raw slider),
  `notes`, `endianness`, and `auto` for a value the client derives rather than
  the user supplying — `sequence`, `packet_length`, `checksum`. `endianness`
  on a parameter matters immediately: SmartDawn declares 88 of them `big`, and
  a consumer assuming little-endian writes those two-byte fields byte-swapped
  with nothing to notice
- Entity keys the catalogue was already using with nothing declaring them:
  `icon`, `precision`, `notes`, `variants`, `command_characteristic`,
  `min_temp` / `max_temp` / `temp_step`, `fallback_characteristic` /
  `fallback_state_characteristic`, `value_template`, and the RPC-style
  `state_endpoint` / `state_command` / `state_path` trio Divoom's panels use.
  `state_mapping` gains a description of the key set the catalogue actually
  puts in it (role keys, `scale`, `on_when`/`on_value`, `options`/`states`,
  bare-integer code tables) while staying open

- `device.category` — a **required** field carrying a broad device class from a
  closed 25-value vocabulary (`light`, `display`, `sensor`, `motor`, `switch`,
  `lock`, `tv`, `printer`, `climate`, `hub`, `vehicle`, `scale`, …). It is the
  field a program branches on, where free-form `device.type` is the field a
  person reads: the mobile app picks the icon it draws beside a scan result
  from `category`, so a device without one is drawn as an anonymous Bluetooth
  address — the same as a device nobody has documented at all. That is why the
  vocabulary is closed and the field is required rather than optional; an
  invented value degrades to the generic icon exactly like a missing one, so
  the schema rejects it instead. Backfilled across all 78 specs, and published
  in both machine indexes (`device-specs/index.json` and the JSON API
  manifest) so a consumer can categorise the catalogue without fetching a
  single spec. Reference specs take `category: reference`, and the schema
  enforces that this agrees with a `reference-` `type` in both directions — a
  device may no more claim `category: reference` than a reference may claim
  `light`, so a standalone consumer validating against the published schema
  cannot publish real hardware as a protocol reference. Locked down by
  `scripts/test_device_specs.py`, which reads the vocabulary out of
  `schema.json` rather than restating it; documented in
  `device-specs/README.md` and `docs/api/spec-format.md`
- A control surface for the two Wemo devices we have hardware for — the smart
  plugs (`F7C063` Mini, `WSP080`, and the Outdoor and Insight plugs that share
  the surface) and the Crock-Pot Smart Slow Cooker. `wemo-devices.yaml` could
  already be *found* and *provisioned* from the file alone; controlling one
  still meant reading prose and knowing UPnP. It now carries `entities` (which
  controls to draw and where each reads its state) bound to a new top-level
  `commands` block (what to send, with the arguments already chosen), both
  naming actions documented in `http_endpoints`. A consumer that already
  renders a BLE spec's entities needs one new transport, not one new device:
  five entities land through the mobile app's own parser today, roles and
  variant scoping intact, with only the SOAP execution missing
- Top-level `commands` in `schema.json` — named invocations for devices with
  no GATT characteristic to hang a command on, keyed by name so an entity's
  role map (`turn_on: plug_turn_on`) resolves the same way whatever the
  transport underneath it is. Two keys carry the weight. `source`
  (`state:GetCrockpotState.time`) says where a client reads a value it is
  *not* the one setting: `SetCrockpotState` carries mode and cook time
  together, so switching a slow cooker to Warm without sending the current
  time back also clears the timer, and a spec that leaves that implicit
  produces exactly that client. `default` is what makes a command sendable at
  all — a control can only send a command whose every blank it can fill.
  `airthings-wave-family` has kept a top-level command catalogue since before
  anything declared one, so the block is deliberately not
  `additionalProperties: false`
- `example` on an `http_endpoints` request and response body, and `example_body`
  on a command — the literal bytes, for the same reason crypto blocks carry
  test vectors: they turn "the device rejects this and I cannot tell which
  half is wrong" into a diff. `scripts/test_wemo_spec.py` renders the plug and
  Crock-Pot commands from the published `arguments`/`parameters` and diffs
  them against those bodies, then drives all four Crock-Pot entities out of
  the published `GetCrockpotState` response and the plug's out of a
  `GetBinaryState` long form — stdlib only, importing none of our code
- `soap_common.eventing` — the UPnP `SUBSCRIBE`/`NOTIFY` flow Wemo devices push
  state on, with the callback header shape (the angle brackets are part of the
  value), renewal on the `TIMEOUT` the device grants rather than the one you
  asked for, and the property names each device sends (`BinaryState`;
  `mode`/`time`/`cookedTime` on the Crock-Pot; `InsightParams`). Polling
  `GetBinaryState` cannot see somebody pressing the button on the device
- `scheduling` — how a device performs an action at a future time BY ITSELF,
  with nothing else on the network. Worth a block of its own because the
  difference is invisible from the control surface and decides what an
  integration can promise: a client can always send an on command at 17:00 if
  it happens to be running, and on a sleeping phone it will not be. Wemo keeps
  a SQLite database of rules that it hands out and takes back over SOAP
  (`rules#FetchRules` → version + URL, `GET` the ZIP, edit, `rules#StoreRules`
  with the base64 wrapped in an XML-escaped CDATA marker that looks like a
  typo and is not), and runs the schedule off its own clock. Documented with
  both tables, two worked rows — one written by pywemo, one captured from a
  device the Wemo app configured — and, as prominently, the limits: a rule's
  action is `1.0` on / `0.0` off / `2.0` toggle, so a scheduled Crock-Pot
  *mode* is not expressible, and the Crock-Pot's own `time` is a countdown the
  appliance runs rather than a start time. `open_questions` names what is
  inference rather than evidence, `DayID`'s encoding first: a schedule written
  from a guessed column fires on the wrong day
- `http_endpoints[].service` — the service an action belongs to, as data. The
  Wemo endpoint descriptions all quoted the SOAPACTION URN in prose, and the
  repo's own tests even asserted the quoting — but a client that must build
  the header for a state read (`GetCrockpotState` is invoked by nothing in
  `commands`; it is only read from) had nowhere to get the URN except parsing
  a sentence. Declared on all ten SOAP endpoints;
  `scripts/test_wemo_spec.py` pins that every endpoint an entity reads state
  from declares it, and that it agrees with the URN the description still
  quotes — two spellings of one fact are only safe while something checks them
- `payload_formats.delimiter` — the separator for a payload that packs several
  fields into one string, so `fields[].index` becomes executable. "Split on
  `|` and take field 0" had been the documented rule for Wemo's `BinaryState`
  for as long as the format has been written down, and prose is not something
  a decoder can follow: every consumer either hardcoded it per device or got a
  plausible wrong answer, since `8|1492338954|…` read whole is not a number
  and a client that gives up there shows a live plug as off. Declared on
  `BinaryState` and `InsightParams`; `scripts/test_wemo_spec.py` now splits on
  the declared value rather than a hardcoded pipe
- `payload_formats.CrockpotMode` — `0` off, `50` warm, `51` low, `52` high, with
  the two things the bare table does not say: the numbers are not an ordering,
  and an unrecognised value must not be folded into `off`, which would tell a
  user their cooker is off while it is heating
- **`tplink-kasa-smart-plug` gains energy monitoring.** The HS110's
  `emeter.get_realtime` — previously only named in the command tree — is now
  a `get_emeter` command with documented returns, and four HS110-only sensor
  entities (Voltage, Current, Power, Total Consumption) whose `state_mapping`
  values are dotted JSON paths from the reply root
  (`emeter.get_realtime.power`, etc.). The field-name quirk is documented as
  data, not folklore: current firmware reports plain float fields already in
  V/A/W/kWh, HS110 hardware v1 reports `voltage_mv`/`current_ma`/`power_mw`/
  `total_wh` in milli-units, and consumers normalize as python-kasa's
  `EmeterStatus` does — both code paths confirmed by a clean-room jadx audit
  of the vendor app (recorded under the spec's `evidence:` block).
  `scripts/test_kasa_spec.py` now pins the get_emeter request to its exact
  framed bytes and decodes a sample emeter reply through the sensor mappings.
  The paths are rooted at the reply root because the reference app's
  `kasaSysinfoFields` flattener lifts only `system.get_sysinfo` replies — it
  needs extending for the nested emeter reply before these sensors resolve
  there
- **`rabbit-air-purifier` becomes consumable, not just documented.** The spec
  — the vendor's own published LAN library, transcribed — gains the
  `commands:` block a client binds (`get_state`/`time_sync`/`get_info` for
  cmd 4/9/255, `turn_on`/`turn_off`, parameterized `set_mode` and
  `set_speed`, ionizer and child-lock toggles), each body carrying only the
  static envelope fields while `id`/`ts` stay runtime-generated per the new
  `client_rendering` note: wrap minified `{id, cmd, ts, data}`, AES-128-CBC
  with the per-device user key, random IV appended as the datagram's last 16
  bytes, one datagram to UDP 9009. The entities are rewritten from prose into
  bindable form — power switch, mode select with static options, fan-speed
  number, air-quality/filter-life/RSSI sensors, ionizer and child-lock
  switches — with state paths rooted at the reply's `data` object, and the
  two candidate BLE provisioning GATT UUIDs move into `identification` as
  hypothesis-marked hints so a BLE scan can flag an unprovisioned unit.
  `scripts/test_rabbit_air_spec.py` (sibling of `test_kasa_spec.py`)
  transcribes the envelope, cipher and substitution rules from the YAML
  alone, reproduces the spec's `example_exchange` plaintexts byte-for-byte,
  and round-trips every command through the cipher; `cryptography` joins the
  dev requirements for it
- **`enphase-envoy` gains a bindable telemetry surface.** A `commands:`
  block names the four local GETs (`get_production_v1`, `get_production_json`,
  `get_inverters`, `get_info`) as invocations, and the sensor entities —
  Solar Production, Lifetime Energy, plus a new Today's Energy — move off the
  unconsumed `state_topic` onto `state_command: get_production_v1` with flat
  dotted-path mappings (`wattsNow`, `wattHoursLifetime`, `wattHoursToday`).
  The flat `/api/v1/production` object is the binding target precisely
  because `/production.json`'s per-type array (`production[i].wNow`) cannot
  be named by a flat path; both forms stay documented. The firmware-7+ JWT
  gating caveat is unchanged and applies to every command.
- **New device: `jlx-laser-distance-meter`.** The Johnson JLX LDM330
  (40-6013) and its rebadge family (the vendor app's own build enum spans
  Johnson Measure-Up, Starrett STR3, Ronix, MeasureMate and more) speak an
  ASCII BLE protocol with no pairing: subscribe to the `f154` notify
  characteristic, write a six-byte init handshake, and the meter streams
  10-byte measurement frames — a 6-char decimal always in meters plus a
  display-unit code — while commands are 13-byte checksummed frames.
  Recovered by clean-room jadx analysis of the Measure-Up app
  (`com.winho.measure_up`, APK hash in the research note); marked untested
  with the open questions (advertised name/UUIDs, the byte-0 prefix,
  error-frame formats) listed for the first hardware session.
- **`schlage-smart-locks` gains its first live-hardware evidence.** A
  read-only BLE + LAN session against a real installed fleet (2026-08-14)
  caught one commissioned lock advertising once — name `SCHLAGE` + serial
  suffix, Allegion's Bluetooth company ID 315 (checked against the repo's
  own registry), MAC embedded in the manufacturer payload — and then
  silence: idle locks advertise rarely enough that a 75-minute scan saw one
  packet, so GATT enumeration stays app-derived. On the LAN the locks make
  no mDNS/SSDP announcements of any kind and no HomeKit `_hap` presence —
  consistent with, not proof of, the no-local-WiFi-API claim. Recorded as
  an `evidence: live_hardware:` block with per-claim verdicts (confirmed /
  not-observed / consistent / untested), names and MACs truncated; the
  DataTransfer UUID's absence from the idle advertisement is logged as
  "not observed", pending a capture from a woken lock.
- **`schlage-smart-locks` WiFi surface, settled from both directions.** A
  code-level audit of the app's WiFi path (com.allegion.leopard 3.6.0;
  research-notes/schlage-wifi-local-surface.md) confirms provisioning is
  100% BLE-driven — the app pushes credentials and the cloud-minted JITR
  blob over the encrypted uWeave channel and never opens a socket to a lock,
  and the lock hosts no softAP or listener — while a full-/16 LAN census of
  the household (88 live hosts, OUI-resolved, candidates port-scanned) found
  no lock-like listener on any host. Firmware: residential images are not on
  the commercial release-notes page; metadata is
  `GET api.allegionengage.com/api/firmware/{platformType}` with a
  server-supplied binary URL and content-length-only verification, and WiFi
  locks can self-download (interior button ×5). The one local WiFi surface
  in the family is the Sense's BR400 adapter: an unauthenticated LAN HTTP
  API including a firmware-update endpoint taking an arbitrary URL —
  accessory-scoped, absent on Encode-family locks. Corrects the JITR status
  enum to 0..5 (no state 6 exists) and records the hardcoded WiFi security
  field.

### Fixed

- **ESPHome addressing and cover-position corrections on `ratgdo`.** Two facts
  the spec had wrong, both from ESPHome's own source. (1) Entity addressing
  changed generation, and in two steps a release apart: `<= 2025.12` matches
  the slugified `object_id` and emits `id: "cover-door"`; `2026.1.0`-`2026.6`
  match the entity NAME with an object_id fallback and add `name_id` (from
  2026.1.3); `2026.7` drops the URL fallback, so URLs are the percent-encoded
  name (`/cover/Door`, `/lock/Lock%20remotes`) while `id` is still legacy; and
  `>= 2026.8` moves `id` itself to `cover/Door` and stops sending `name_id`.
  2026.7 is the release that punishes deriving a URL from `id`. Paths and `state_topic`s move to the name form
  current ratgdo firmware requires, with the legacy form documented and the
  rule for picking one at runtime (read the identifier out of `/events`; a
  wrong form is a 404, never a silent no-op). (2) `set?position=` takes
  ESPHome's cover scale `0.0`-`1.0`, not a percentage — the old `0..100`
  `uint8` meant every "half open" request drove the door fully open. Also:
  the legacy `api: password:` was removed in ESPHome 2026.1.0, and
  `api_encryption` vs `api_encryption_supported` distinguish "PSK set, Noise
  required" from "Noise-capable, still accepts plaintext".

- `tplink-kasa-smart-plug` stops offering the energy meter on plugs that do not
  have one. The four emeter sensors were unscoped, so a consumer drew Voltage /
  Current / Power / Total Consumption on an HS100, HS103, HS105 or KP105 —
  models with no metering hardware, which answer `emeter.get_realtime` with an
  error — leaving four tiles permanently unavailable. The spec now carries a
  `device.variants` table of the six covered models, each identified by a new
  `identification.model_prefix` (matched as a prefix against `get_sysinfo`'s
  `model`, because the reply is `"HS110(US)"`, region suffix and all), and the
  sensors carry `variants: ["HS110", "KP115"]`. `get_sysinfo`'s `feature` field
  is documented alongside as the better runtime test — `"ENE"` in that
  colon-separated list means this unit has the meter, which is what
  python-kasa's `has_emeter` checks and what stays correct when a new model
  ships.

- `tplink-kasa-smart-plug` makes the HS110 hardware-v1 emeter reply actually
  resolvable. Hardware v1 does not merely scale its readings, it *renames*
  them: `voltage_mv` / `current_ma` / `power_mw` / `total_wh`, in milli-units,
  with the modern keys absent from the reply entirely. The sensors' dotted
  paths therefore found nothing on that hardware and prose telling a consumer
  to divide by 1000 could not help — there was no key to divide. Each sensor
  now declares `state_mapping.value_fallback` (`path` plus `scale: 0.001`), the
  legacy field family is declared in `get_emeter`'s `returns` rather than
  described only in prose, and `scripts/test_kasa_spec.py` decodes both reply
  shapes through one reader. The fallback is deliberately not a variant split:
  a consumer ignoring `value_fallback` keeps working on current firmware,
  whereas two entities per reading would make a consumer ignoring `variants`
  draw every meter tile twice.

- `schlage-smart-locks` stops using the BLE address as lock identity.
  `discovery.identity.stable_keys` was `["address"]`, contradicting the
  2026-08-14 live-hardware finding recorded in the same file: both observed
  lock addresses have the locally-administered bit set, so these are
  random-static addresses the lock may rotate — a client keying on one either
  loses a lock it already knows or enrols the same lock twice. Identity is now
  the full `SCHLAGE<8 hex>` local name, whose suffix is serial-derived and
  survives a rotation, with the address demoted in `identity.notes` (a new,
  documented key) to an ephemeral connection locator to be re-resolved by
  scanning. Discovery gains the two match rules the evidence supports —
  Allegion manufacturer-data company ID 315, and the `SCHLAGE` name prefix —
  ahead of the DataTransfer service UUID the one captured advertisement did not
  carry. The sighting record's "public Bluetooth address with OUI `B7:AC:C2`"
  is corrected: that prefix is not a vendor OUI, and whether the MAC embedded
  in the Allegion payload is the stable public address or a copy of the
  rotating one is called out as unresolved, for the planned HCI-snoop session.

- Nineteen specs kept their reference links under a top-level `references:`
  key that nothing reads. `helpful_urls` is the field the index generator and
  the JSON API pick up, so 126 links — teardowns, protocol write-ups, FCC
  filings and the working implementations the specs were derived from — sat
  in the YAML and never reached a generated artifact. They are now
  `helpful_urls` entries with a `title` and a `description` saying what each
  link is good for, as the schema wants: `ble-pulse-oximeter`,
  `bmw-motorcycle-diagnostics`, `cat-printer`, `divoom-pixoo`, `ember-mug`,
  `etekcity-smart-scale`, `gerbing-thermogauge`, `govee-h5075-thermo`,
  `govee-h5080-plug`, `govee-h6001-bulb`, `hotwired-heated-gear`,
  `iledcolor-led-panel`, `inkbird-ibs-th`, `jlx-laser-distance-meter`,
  `m6-fitness-band`, `omron-connect`, `oral-b-io-smartbrush`,
  `thermopro-tp357` and `triumph-tiger-900`.

- `govee-h5080-plug` and `govee-h6001-bulb` filed their command byte
  sequences under `payload.bytes`, which the schema does not define. Only the
  mobile Rust crate could still read them, and only because it carries a
  bespoke shim for this exact misfiling; to the JSON API, the index and
  anything else working from the schema, every command in both specs was a
  command with no bytes. The plug's frames were already complete 20-byte
  frames and move to `value` unchanged. The bulb's were 3-to-7-byte prefixes
  of a 20-byte frame, so the shim emitted short writes the hardware rejects —
  they are now written out in full: fixed frames (`power_on`, `power_off`,
  `keep_alive`) as `value` with the byte-19 XOR computed, and the
  parameterized ones (`set_brightness`, `set_color`, `set_color_white`) as
  `template` plus `parameters`, which is what a brightness slider needs in
  order to be more than one hardcoded level. Three packet descriptions
  counted a zero byte too many and now agree with the frames beside them.

- `schema.json` closes the two doors those mistakes walked through, against
  the permissive habit of the rest of the file. A top-level `references:` is
  now rejected outright, and a command's `payload` takes only `key` and
  `value_type`. Both are cases where an unknown key is not bespoke metadata
  travelling alongside the standard fields — the design the permissiveness
  exists for — but a standard field spelled wrong, which nothing downstream
  can distinguish from a key it was meant to ignore. A `references:` nested
  inside a bespoke block (devolo's `zwave:`) is prose citation and stays
  legal.

- `roku-ecp` corrects the "Control by mobile apps" gating from a live
  2026-08-11 probe of the OS 15.2.4 fleet: the middle **Limited** position
  refuses more than the OS 14.1 notice implies — `/query/apps` answers
  "ECP command not allowed in Limited mode." as 400 on one TV and 403 on
  two others (the same TV switching spellings within minutes), and
  `/query/media-player` answers 403, while `/query/device-info` and
  `/query/active-app` stay open. Also documents **ECP2**, the authenticated
  WebSocket session the official app uses, from a jadx teardown of The Roku
  App (Official) 14.0.0.9462138 plus a live re-implementation: client-id
  auth needs no Roku account (the secret ships in the APK), and over it
  `query-apps` and `key-press` answer 200 even in Limited mode.

- `schema.json` no longer defines the parameter `auto` key twice. The
  checksum extension added a second `"auto"` member to the same `properties`
  object instead of extending the first; JSON objects cannot carry duplicate
  keys, so permissive loaders silently kept whichever one they preferred and
  a strict loader could reject the whole schema. One definition remains,
  merging both descriptions (the checksum algorithm and the
  never-render-as-a-control consumer rule)
- `urevo-walking-pad` research note: the `set_speed_and_slope` example frame
  carried checksum `0x73` — the pre-XOR sum, contradicting the note's own
  formula `((B + C + payload) & 0xFF) ^ 0x5A` and every literal frame beside
  it (stop/pause/resume/status all verify). The example now shows `0x29`, a
  frame a pad should actually accept. The two `query_*_config` frames'
  checksum comments still do not reproduce their dumped bytes under any
  consistent rule and are left as dumped — flagged for re-verification
  against the disassembly rather than silently "corrected"
- `airthings-wave-family`'s radon entities no longer claim
  `device_class: volatile_organic_compounds_parts`. Radon in Bq/m³ is a
  radioactivity concentration, not a chemical one, and the class was not
  cosmetic: a class-driven consumer would band, convert or chart the reading
  against VOC ppb semantics — Home Assistant validates the class/unit pair
  and Airthings' own VOC thresholds (250/2000 ppb) are nothing like its radon
  ones (100/150 Bq/m³). There is no radon device class to claim, so the
  entities carry `icon: mdi:radioactive` and the unit says the rest
- `airthings-wave-family`'s radon entities also dropped the "Wave Plus"
  variant claim from the Gen-1-service bindings (`b42e01aa`/`b42e0a4c`):
  those characteristics live on the Gen 1 air sensor service and were never
  confirmed on Plus hardware, whose radon the vendor app reads from the
  combined packet (now bound by dedicated Wave Plus entities)
- A `source` parameter no longer carries a `default`, and the schema now
  forbids the pair outright. Review (PR #16) caught what the first published
  version got wrong: `default: 0` sitting beside every Crock-Pot read-back as
  a "fallback" is a renderer papering over a failed read with a constant —
  a cleared timer when changing the mode, or `mode: 0` stopping a RUNNING
  cooker when the user only adjusted the time, with nothing on screen saying
  so. The two keys answer "the caller supplied nothing" with opposite
  instructions (substitute the constant vs. fail the write visibly), so a
  parameter now carries exactly one; the stray `required: true` on read-backs
  is gone too, since `required` means the caller supplies it and a read-back
  is the client's job. `scripts/test_wemo_spec.py` renders the failure paths:
  a mode change without the read-back value raises, and only `turn_off` — the
  one write with nothing to read first — renders from a cold start
- `scheduling.supported` is scoped. It said `true` for the whole family while
  `open_questions` admitted nobody knows whether the appliance classes honour
  rules at all — so a consumer branching on the field would advertise
  on-device scheduling for a slow cooker nobody has scheduled. `applies_to`
  (new schema key) names the eight switch-family variants the evidence
  covers; outside the list the honest reading is UNKNOWN, not yes
- The empty-rules-database recovery path is now implementable: the seven
  tables beyond RULES/RULEDEVICES were named but not described, so a client
  whose device 404s the database download (never held a rule) could not
  build the empty one the spec tells it to create. All nine tables' columns
  are now transcribed from pywemo's ORM — the same code that both reads real
  devices' databases and creates the empty one — including the two standing
  oddities (RULES.Sync, INTEGER holding 'NOSYNC'; BLOCKEDRULES.ruleId, a
  string where every other rule id is an integer)
- The Crock-Pot variant no longer reads as though `GetBinaryState` were a state
  reading on it. It listed the action under `basicevent` beside the two
  Crock-Pot ones and said nothing further, so the obvious implementation — the
  one every other Wemo switch uses — ships a cooker that reads as permanently
  off with a toggle that springs back, and nothing in the response says why.
  The device answers `0` there whatever it is doing; on/off is `mode != 0`
  from `GetCrockpotState`. Said in the variant, at the `GetBinaryState`
  endpoint, on the entity that had to avoid it, and pinned by a test. Also
  spelled out that the appliance actions live on `basicevent` rather than the
  `crockpotevent` service catalogued next to them, which is marked
  `hypothesis` — it came from the Jarden family's shape, not from a
  Crock-Pot's own `setup.xml`, and nothing drives it
- `hotwired-heated-gear`'s climate entity can be driven at all. Its write
  characteristic carries an 8-byte `AA <status> <level> 00 00 00 00 55` frame,
  so there is no bare value for the direct-write path to write, and the command
  that builds the frame sat in a top-level `commands:` block — a byte-by-byte
  `frame:` table no consumer reads. `set_heat` is a real characteristic command
  with a template now, and the entity binds to it explicitly; `status` defaults
  to ON so a level control supplies only the level. The duplicate top-level
  block is gone rather than left to disagree with it, with its worked hex
  examples, echo acknowledgment and 3-second retransmit folded into the
  command's description
- `seeblue-motorcycle-led`'s framing no longer claims `checksum: sum`. The
  enum's `sum` means the sum itself is appended and this protocol appends its
  8-bit two's complement, so a consumer executing the generic field would emit
  a different final byte on nearly every frame. The scheme states the real
  algorithm; a near-miss generic value contradicting it is worse than no value
- `smartdawn-smart-lights`' BIN notes told a reader to open with
  `M_DEV_START + M_DOODLE_START`, which the same spec's feature block warns
  blanks the canvas. That sentence is the one a byte-level implementer reads
- **Two specs failed to parse outright, and each was a key saying something
  the vocabulary did not define.** Both are now fixed, and both classes are
  pinned by `scripts/test_device_specs.py` so they cannot come back quietly.
  - `fardriver-controller` declared `data: {type: bytes, min: 1, max: 26}`,
    meaning "1 to 26 bytes". `min`/`max` bound a *number* everywhere else, and
    a run of octets has no numeric range, so a consumer reading it that way
    rejected the parameter and lost the whole 500-line spec with it. `bytes`
    parameters now use `min_length`/`max_length`, and the schema rejects
    `min`/`max` on one — the two readings were indistinguishable and each was
    plausible.
  - `seeblue-motorcycle-led` spelled its transport envelope into nine command
    templates as `{message_length}`/`{message_index}`/`{checksum}`
    placeholders that no command declared and no client could fill, while the
    packet a client could actually send sat in `payload_template`, which
    nothing reads. Those bytes belong to the framing layer, so the
    characteristic now declares `framing.scheme: seeblue_envelope` (new, beside
    `daniao_fragment`) and every command's `template` is the packet alone —
    which is what the framing contract already said it should be. A further 26
    commands referenced parameters they never declared; those are declared now
    too. The spec went from 0 usable commands to 36.

### Removed

- `parameters.color_order` — a per-command declaration of RGB channel byte
  order, sitting beside a `template` that already emitted the channels in an
  order. Two statements of one fact with no stated precedence, so a spec whose
  two halves disagreed had no correct reading. All eight uses said `rgb` next
  to a template already naming `{red}`/`{green}`/`{blue}` in that order, and
  the schema's own example — "Shining Mask uses 'rbg'" — contradicted the
  Shining Mask spec, which says `rgb` and cites three public implementations
  for it. The template is the byte order: a device wanting GRB is written
  `template: ["{green}", "{red}", "{blue}"]`

### Changed

- `device-specs/index.json` is now built and committed by CI (the
  `publish-index` job) on every push to main instead of by hand in each spec
  PR. It is a generated file that every spec branch touched, so any two open
  spec PRs conflicted on it — 60 kB of machine-written JSON whose only honest
  resolution is to regenerate. Branches no longer carry it at all: a PR that
  modifies it fails `validate-specs`, which still *builds* the index (and so
  still catches a spec the generator chokes on) but no longer diffs it against
  the committed copy. The file stays checked in because it is a shipped asset —
  the mobile app vendors this repo as a subtree and bundles it — so consumers
  see no change beyond it landing one commit after the spec rather than in the
  same one. `scripts/generate_index.py` gained `--check` (report staleness,
  write nothing) and a `collect_entries()` entry point the tests use to verify
  coverage without touching the working tree
- Every key used in the blocks a client *executes* — `entities`,
  characteristic `format:` fields, commands and their `parameters` — must now
  be one `schema.json` declares, enforced by `scripts/test_device_specs.py`
  against
  the schema itself rather than a list of known slips, so an invented key
  fails too. Permissiveness is there to let a spec record vendor detail the
  vocabulary has no word for yet; in an executed block it means an invented
  key is not an extension but a control that silently does nothing. This
  generalises the existing `device.identification` near-miss check, which
  caught the same defect one name at a time
- `hotwired-heated-gear`'s entities now reach a consumer. Its climate entity
  declared `write_characteristic`, which nothing reads — the vocabulary is
  `command_characteristic` — so the entity that exists to set the heat level
  had no write path at all. Its battery sensor's code table was under
  `mapping` rather than `state_mapping`, and shaped as a list of single-key
  maps rather than a map, so it reached nothing either
- Four `format` fields in `airthings-wave-family` and `pax-vape` spelled their
  per-field caveat `description`; the declared spelling is `notes`
- `proglow-motorcycle-led` stated its channel bit masks in a bespoke
  `channel_masks` table beside a `channel_mask` parameter declared as a plain
  0-15 range. The vocabulary for "these exact values, with these names" is
  `allowed` + `labels`, which a consumer renders as a picker — so the masks are
  now reachable rather than being a table only a human could read
- The nine specs that already carried an ad-hoc `category` now use the
  controlled vocabulary: `smart_lock` → `lock` (Kevo, Nuki, Schlage),
  `automotive` → `reference` on the three published-protocol references
  (SAE J1979, ISO 14229, ISO 15765-2), `environmental` → `sensor`
  (SensorPush), `kitchen` → `sensor` (ThermoPro TempSpike). Nothing consumed
  those values — the mobile Rust parser swept `category` into `extensions`
  unread — and the four spellings for what turned out to be three classes are
  the drift the closed vocabulary exists to stop

- Number semantics in the device-spec schema (`$defs/number_semantics`): every
  numeric wire value — BLE command `parameters`, characteristic `format`
  fields, `bus` message fields, `payload_formats` fields — can now say what it
  *means*: a `unit`, an invertible linear transform (`scale` /
  `value_offset`), a `values` code table, and the C-vs-F machinery
  (`unit_source: fixed | device_setting` with a required `unit_reference` and
  a `unit_values` map) for devices such as the Inkbird iBBQ that transmit
  temperatures in whichever unit they are currently set to. Command
  parameters also gained `description`, `number` entities gained
  `min`/`max`/`step` in decoded terms, and HTTP/MQTT payload fields gained
  `unit`. Backfilled as worked examples: Ember Mug (fixed centi-°C wire unit
  vs display-only C/F characteristic, plus `values` tables for liquid state,
  volume and push events), Gerbing ThermoGauge (`value = raw × 0.5 + 85` °F —
  the `value_offset` case), Inkbird iBBQ (device-setting units), Wemo
  InsightParams (mW / mW·min columns). Contract-tested by
  `scripts/test_schema_number_semantics.py`; documented in
  `device-specs/README.md` and `docs/api/spec-format.md`

- `registries/` — the IEEE MAC address block listings (MA-L, MA-M and MA-S) and
  the Bluetooth SIG company IDs and service UUIDs, vendored as sorted
  fixed-width TSV so a consumer can binary-search the raw bytes and name a
  device that is in no catalogue at all. Regenerated by
  `scripts/fetch_registries.py`; invariants enforced by
  `scripts/test_registries.py`; provenance, licensing and the "an OUI names
  whoever bought the block" caveat in `registries/SOURCES.md` and
  `docs/api/registries.md`
- `device.identification.mac_prefixes` and `device.identification.manufacturer_data`
  in `schema.json`, so a scanner can rank an advertisement as *likely one of ours*
  before connecting — and `docs/api/spec-format.md` now explains why the four BLE
  identification signals are not equally strong, with `mac_prefixes` documented as
  a ranking hint that must never on its own claim a device is supported
- A per-entry `confidence` on `mac_prefixes` (`low` — the default — `medium`,
  `high`), because "weakest signal" was hiding a spread that matters: `C4:7C:8D`
  is an IEEE Registration Authority block that fifteen unrelated companies hold
  28-bit slices of, while `00:17:88` really is Philips Lighting's. An entry may
  now be a bare string (still `low`) or a `{prefix, confidence, notes}` map, so
  the finding that produced the verdict travels with it. Consumers can rank the
  two apart instead of flattening every OUI to the same hint — and a shared
  block can no longer act as half of a "two signals agree" promotion
- `device.identification.local_name_prefixes`, for a family sold as several
  rebadged models. `local_name_prefix` holds one string, so
  `inkbird-bbq-thermometer` — eight names, no shared prefix — had been carrying
  a `local_name_prefixes` key that was not in the schema and that no consumer
  read, leaving that family with no working name signal at all. The entries are
  alternatives, not a conjunction: matching any one means what matching the
  singular key means. Written up beforehand as P11 in
  `docs/contributing/spec-evolution.md`, now marked landed
- Identification data backfilled from what the specs already documented in prose or
  under `discovery`: manufacturer-data company IDs for Govee H5075, SwitchBot,
  Shining Glasses and the Oral-B iO (which had no `identification` block at all and
  advertises no service UUID, so the company ID is its only pre-connect signal), and
  MAC OUIs for Mi Flora and the Hue bridge

### Fixed

- **Two identification signals that named the wrong device, and one that named
  none.** The Hue bridge declared `upnp:rootdevice` and
  `urn:schemas-upnp-org:device:Basic:1`; Roku declared `_airplay._tcp`; lifx-z
  and rachio-controller declared `_hap._tcp`. Those are the generic UPnP,
  AirPlay and HomeKit announcements — every router, printer, NAS, Apple TV and
  HomeKit accessory on the link answers one of them, and a consumer treating a
  matched service type as identification badged all of them with those product
  names. Removed from `identification` (the `discovery` blocks still document
  them, because they *are* how you find these devices — they just cannot say
  that what you found is one). The Oral-B's `company_id` was the wire bytes
  read big-endian, `0xDC00` = 56320, which is unassigned; BLE carries the ID
  little-endian so the real value is 220 (Procter & Gamble, as the file's own
  byte map said) — and since that spec declares no local name and no service
  UUID, the brush could not be matched at all. The free-form
  `device.manufacturer_id` and three lines of prose still quoted `0xDC00`
  alongside the corrected value, telling a human reader the unassigned number;
  they now read `0x00DC` and say which end of the wire that is
- **SwitchBot no longer claims every Nordic and ESP32 device.**
  `additional_company_ids: [89, 741]` listed Nordic Semiconductor and Espressif
  — the SoC vendors' own assignments, carried by default by an enormous
  population of unrelated products — while the schema defines entries there as
  equivalent to `company_id`. Moved to prose, matching how
  `govee-h5075-thermo` already reasons about Nokia's widely-squatted 0x0001
- **Wemo's SSDP targets reach a consumer.** They lived only in the nested
  `identification.ssdp.search_targets` block, which sweeps into extensions, so
  the family the SSDP transport exists for ranked on its port alone. Added the
  flat `ssdp_search_targets` the matcher reads, alongside the nested M-SEARCH
  recipe — all seventeen vendor-specific targets, including the `motion`,
  `sensor` and `outdoor` types and the six Holmes/Mr. Coffee ones, which nine
  models in the file's own `variants` block answer on and nothing else does
- **`ssdp_search_targets` and `manufacturer_data.description` are now declared
  in the schema.** Both were in use and read by consumers but undeclared, so
  they validated only because `identification` has no `additionalProperties`,
  and the next typo in either would have been another silent no-op. The
  near-miss test now also asserts that every key it *recommends* is one the
  schema declares — it had been pointing authors at `ssdp_search_targets` while
  that key was itself undeclared
- **`fetch_registries.py` cannot silently destroy the vendored registries.**
  The builders key off literal upstream column headers, so a renamed column (or
  an error page served with a 200) made every row fail its width check,
  `_render([])` returned `""`, and the script overwrote a good file with an
  empty one and exited 0 — while `--check` in that state printed "run
  fetch_registries.py to refresh", i.e. the command that does the damage. Now
  each builder has a minimum-row floor and refuses to write below it. Reads and
  writes also pin `newline`, so regenerating on Windows cannot put CRLF into
  files whose contract is byte-offset binary search (and `--check` can no longer
  translate it back and report OK). A tautological test that recomputed its own
  constant is replaced by ones that check the floors cover every builder, that
  the committed data clears them, and that no registry contains a CR byte
- **`mac_prefixes` can express a 28- or 36-bit block.** The schema pattern —
  and the conventions test beside it — required whole colon-separated octets,
  so the only prefixes an author could write were the 24-bit MA-L ones. That is
  the width the confidence flag exists to warn about: `C4:7C:8D` is fifteen
  unrelated companies. Both now accept a trailing half-octet, matching the
  6-to-10-hex-digit rule the consumer already applied and the MA-M/MA-S tables
  vendored in `registries/`. Mi Flora, whose note had said in so many words that
  it could not express what it knew, now carries `C4:7C:8D:6` at `high` — sole
  assignment to HHCC Plant Technology, the OEM in its own model number — with
  the enclosing 24-bit block kept at `low` for octet-only consumers
- **The documented `additional_company_ids` example was the anti-pattern.**
  `docs/api/spec-format.md` showed `[89, 741]` — Nordic and Espressif, the two
  SoC-vendor IDs stripped from `switchbot-ble` two entries above — so an author
  copying the canonical example reintroduced the bug. Now shows a vendor's own
  second allocation (Google's 224 and 398), with the SoC case called out as the
  thing never to put there
- **`fetch_registries.py --check` ran at all.** The freshness comparison read
  its file with `Path.read_text(encoding=..., newline="")`, and `read_text` only
  grew a `newline` parameter in Python 3.13 — this project targets 3.12, so the
  check downloaded all five registries and then died on a `TypeError` before
  comparing one of them. Spelled as `open(...).read()`, which has taken
  `newline` since forever

- Two `identification` keys that no consumer has ever read. Roku declared
  `ssdp_search_target` and WLED `mdns_service_types`; neither is a schema key,
  and `identification` sweeps unrecognised keys into extensions rather than
  rejecting them, so a singular/plural slip is not an error — it is a silent
  no-op. Roku's `roku:ecp` is an exact, unambiguous SSDP target and it reached
  nothing. WLED's plural only added `_http._tcp`, which every web-serving device
  answers, so that one is dropped rather than migrated, with a note saying why.
  A new conventions test fails on the whole class. `inkbird-bbq-thermometer`'s
  `local_name_prefixes` was the same slip but could not be renamed — the family
  ships under eight names and the singular key holds one — so the schema grew
  the plural key instead (see Added), and the spec now reads as written
- The Lutron Caséta bridge carries no `mac_prefixes` after all. Its captured
  address `b8:94:d9:…` sits in a Texas Instruments block — it identifies the
  radio module inside the bridge, not Lutron, and listing it would have flagged
  every TI-radio device on the network. Found by checking the OUI against the
  newly vendored IEEE registry, which is the point of vendoring it
- `docs/protocols/standards-and-references.md` — the published standards this
  registry does or should cite instead of re-deriving them: Bluetooth SIG
  Assigned Numbers, the GATT Specification Supplement, the Base-UUID shorthand
  rule, the Nordic bluetooth-numbers-database, BTHome v2 for passive beacons, the
  CRC RevEng catalogue for reproducible checksums, and the automotive/interchange
  standards already cited by the OBD and `bus` specs
- `docs/contributing/spec-evolution.md` — a standing, evidence-backed list of
  proposed schema improvements (reproducible checksum descriptor, SIG-standard
  markers, `format` endianness and bit-fields, symmetric BLE command responses,
  first-class advertisement payloads, a normalized capability vocabulary, and
  SemVer for the schema), each with a compatibility note, informed by a
  comparison with the Buttplug BLE device-abstraction library
- Optional top-level `helpful_urls` and `helpful_videos` fields in device specs,
  with HTTP(S)-only reference entries and generated index/API exposure for
  website "Further reading / Watch" sections
- SPOTLED LED panel device doc, device spec and target starter — the OEM matrix-panel family
  (hats, badges, packs, banner signs) behind `com.led.spotled`, now the canonical home for the
  `0xFF20` protocol
- LED sign & panel design app survey (`docs/devices/led-sign-apps.md`) mapping design apps to
  device families, OEM platform clusters, and a triage checklist for unknown signs
- CoolLEDX / CoolLED1248 device doc, device spec and target starter — the unbranded BLE LED sign
  platform behind most AliExpress/Amazon car, bike, backpack and badge signs
- Target starters for iLEDColor (`com.led.iledcolor`), LED space (`com.yj.led`) and
  Divoom Pixoo (`com.divoom.Divoom`)
- OBD-II / vehicle diagnostics support: `docs/protocols/obd2-common.md` covering
  connectors (SAE J1962, ISO 19689), transports, ISO-TP framing, UDS services and
  capture methodology
- OBD-II Bluetooth adapter (ELM327 / STN) device doc and spec — BLE GATT families,
  Bluetooth Classic SPP, and the AT/ST command set
- Triumph Tiger 900 device doc, target spec and device spec, including the recovered
  service interval reset message (`33 <km/100>` / `34 <miles/100>` on CAN 0x701 to the
  instrument cluster) and the surrounding diagnostic surface — four separate stacks,
  UDS DIDs, DTC read/clear, ABS bleed, TPMS/immobiliser and instrument settings —
  derived from static analysis of the freeware TigerTool V3.51 and independently
  confirmed by decompiling TuneECU 23
- `obd` block and `obd2` protocol value in `device-specs/schema.json`, with a
  per-fact `verification` level so untested hypotheses cannot be mistaken for facts
- OBD-II device classification: `obd.role` (vehicle / adapter / module),
  `obd.adapter_profile` capability tiers (basic-clone, standards-elm327,
  advanced-stn, native-can), and per-request `command_class` (basic vs advanced)
  with a `requires` capability list, so a consumer can tell before connecting
  whether a given adapter can run a given command
- BMW motorcycle diagnostics device doc and spec — BMW's 0x6F1 D-CAN addressing with
  CAN extended addressing, the service interval data model (distance/date/valve-clearance),
  cluster-owned service data, module list, and the service reset itself — UDS
  WriteDataByIdentifier on BMW's 0xE1xx DIDs (`2E E1 2B/2C/2D`) with matching reads —
  recovered from the shipped MotoScan app
- BMW motorcycle / MotoScan target starter (`de.wgsoft.motoscan`) — the same
  service-interval-reset problem as the Triumph work, with an analysis plan and the
  observation that the app vendor also makes the UCSI-2100 adapter whose 255-byte
  message support exists because BMW's protocols need it
- Named OBD-II adapter coverage: UniCarScan UCSI-2100, OBDLink MX and OBDLink MX+,
  with per-model capability profiles, plus an `alt_can_bus` capability (Ford MS-CAN /
  GM SW-CAN) and a tool-requirement matrix covering FORScan, TuneECU, TigerTool,
  MotoScan, BimmerCode, OBD Fusion and Torque Pro
- `scripts/obd_discover.py` — read-only ECU and DID reconnaissance over an
  ELM327-class adapter, plus working vehicle modes: `--triumph-sia` /
  `--triumph-reset` for the Triumph cluster and `--bmw-scan` / `--bmw-module` for
  BMW's 0x6F1 addressing. The BMW scan supplies the module addresses the decompile
  did not; the Triumph reset reads state before and after and refuses to run
  without `--yes-write`
- Vendor ECU-description file references in the schema: `obd.description_files` at
  vehicle and per-ECU level for BMW/EDIABAS SGBD `.prg` and `.grp` files (plus ODX,
  PDX, CDD, A2L and DBC), and per-request `job` / `results` linkage so a recovered
  frame ties back to its authoritative definition. Files are referenced and
  checksummed, never redistributed
- Triumph odometer reply decoded from TigerTool's parser: `0D 01` answers
  `704 8D 01 <b1> <b2> <b3>`, a 24-bit big-endian value in kilometres, with
  `5E 01` -> `704 DE` flagging a TFT dash and selecting which mile divisor
  (1.60934 vs 1.6099895) the tool applies
- Initial device setup (provisioning) coverage:
  - `device.setup` block in `device-specs/schema.json` — onboarding methods,
    factory reset procedures, rebinding, and credential handling
  - `device.setup` populated for every device spec, including the OBD-II
    vehicles and adapter, where `factory_reset.applicable: false` records
    that a vehicle has no reset rather than inventing one
  - `docs/protocols/device-setup.md` — cross-device onboarding patterns for
    WiFi (SoftAP) and BLE devices
  - `docs/devices/wemo-setup.md` — Wemo factory reset, provisioning over the
    device's setup AP, and rebinding to a new network via `ReSetup`
- `scripts/test_wemo_scaffolding.py` — pins the Wemo scaffolding to the spec it
  verifies, so a script that has drifted cannot pass for a verified document.
  Skips cleanly when the scripts are removed
- `scripts/test_wemo_spec.py` — proves the Wemo spec is implementable from the
  spec alone for all three client jobs (discover, control, provision):
  transcribes the published protocol using only the standard library and
  `openssl`, and asserts the transcription reproduces the spec's own examples
  and test vectors
- `docs/api/spec-format.md` — how to read a device spec, with the `setup` block
  covered field by field
- `scripts/test_device_specs.py` — cross-spec consistency checks for conventions
  the schema cannot express (explicit `verified`, reset procedures with steps,
  `rejoin` answering the router-replacement question, and so on)
- Schema documents the well-known `setup` extension blocks — `payload_formats`,
  `timing`, `troubleshooting`, and a much richer `credential_encryption`
  including `algorithm_steps`, `variants` and `test_vectors`
- `wemo-devices.yaml` is now implementable on its own: SOAP wire format,
  `MetaInfo`/`ApList` payload layouts, the encryption algorithm step by step
  with reproducible test vectors, timing constants and a troubleshooting table
- `requirements-dev.txt` and `pyproject.toml` — ruff and pytest configuration
- CI `lint-and-test` job running `ruff check` and `pytest`
- Initial project structure
- Device documentation template
- Getting started guides
- MkDocs Material theme configuration

### Changed

- Reframed the OBD-II guardrails for repair-café use: maintenance writes (service
  interval resets, TPMS sensor IDs, clearing recorded faults) are in scope and are the
  point, with a function-risk tier table and bench sequences for the Triumph and BMW
  service resets
- Coding, flashing, immobiliser and key work are documented and flagged
  `advanced: true` in the schema rather than excluded — reviving an old bike needs
  them. Only odometer falsification and work on a moving vehicle stay out
- LEDs2Rave4 / Lunchbox Dream LED docs now map each product generation to its design app
  (LED CHORD → SPOTLED → iLEDColor) and document the SPOTLED framed BLE protocol on `0xFF20`,
  corroborated against `python-spotled`
- The Wemo protocol now lives in `device-specs/devices/wemo-devices.yaml`
  rather than in scripts: the SSDP datagram and response handling, the rule
  separating Wemo from other UPnP responders, the description parse rules
  including Belkin's vendor extensions, the SOAP wire format, and
  `payload_formats` for `BinaryState`, `InsightParams` and `MetaInfo`.
  `scripts/wemo_discover.py`, `wemo_control.py` and `wemo_setup.py` are
  retained only as verification scaffolding until the spec has been checked
  against hardware, and are marked as such (#16).

### Fixed

- `InsightParams` was documented without the `wifipower` field, which shifts
  every power reading one column left — now published field by field with an
  example
- `test_build_index.py`: hardcoded device list had rotted into a failing test
- `mkdocs.yml`: ten device pages existed but were missing from the nav
- `docs/devices/wifi-discovery.md`: content appeared above the page title
- `docs/devices/vector-robot.md`: corrected the repository URL and a heading level
- `docs/devices/discovery.yaml`: split into separate YAML documents; the four
  examples shared one top-level key and collided
- Device specs: removed `local_name_prefix: ""` values, which match every
  BLE device when used as a scan filter
- `targets/wemo-devices.md` claimed WiFi provisioning was app-only and out of
  scope, gave the setup AP prefix as `WeMo.Setup.`, and called `InsightParams`
  colon-delimited — all three contradicted by this branch's own findings
- `VERIFICATION_REFERENCE.md` now says on its face that it is not reproducible,
  since its APK column probes the gitignored workspace directory (#18)
- Wemo SOAP requests put action arguments in the service namespace
  (`<u:BinaryState>`); UPnP arguments are unqualified, and the request body now
  matches the wire format pywemo and ouimeaux send
- Wemo setup: the passphrase length suffix was not zero-padded, so any length
  below 16 produced a blob the device rejects; MetaInfo field order was
  documented backwards (field 0 is the MAC, field 1 the serial); only one of
  the three encryption variants was implemented; `ReSetup` was called without
  its required `Reset` scope argument; and `ApList` parsing did not skip the
  header line or read the auth/cipher pair from the last column
