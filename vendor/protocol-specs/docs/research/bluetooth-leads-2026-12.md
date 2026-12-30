# Bluetooth Leads, December 2026

105 products that use Bluetooth but whose protocol we do not have. Each is a
starting point: the product, its app if we found one, and usually a page about it. Most come
from a search on 2026-12-27. The devices from that search that we could document have
[pages of their own](../devices/index.md).

Nothing here was tried on hardware. Check `device-specs/devices/` and `research-notes/`
before starting on one, because this page is not updated as specs are added.

To move one forward: get the app from the package name, find its service and messages by static
analysis, and compare them with a capture from a device you own. See the
[clean-room rules](../CLEANROOM_RULES.md).

## Heated clothing

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| Comfytemp K-series heating pads | Comfytemp | BLE | Comfytemp (`com.yicai.comfytemp`) | Each model has its own messages. [Source](https://apps.apple.com/us/app/comfytemp/id1635269712) |
| DEWBU heated vest (2026) | DEWBU | BLE | DEWBU Connect (`com.dewbu.mobile`) | Service `fff0`. The app has to authenticate, and how is not known. [Source](https://dewbu.com/pages/app-download) |
| iHood heated slippers and other WARM UPING products | iHood and others | BLE | WARM UPING (`com.geecare.hotsocks`) | No UUIDs or messages found. [Source](https://www.ihoodwarm.com/products/heated-slippers-for-men-and-women) |
| Infraway L1 back wrap | Infraway | BLE | Infraway (`com.ReliefTechnologies.relief`) | Nordic UART service, name L1 or R1. Message numbers are known, their contents are not. [Source](https://apps.apple.com/us/app/infraway/id1445918941) |
| Milwaukee M12 heated gear | Milwaukee | BLE | Milwaukee Heated Gear (`com.milwaukeetool.heatedgearapp`) | Service `08da787a-c72d-11ed-afa1-0242ac120002`. Messages of 5 and 6 bytes, only partly understood. [Source](https://apps.apple.com/us/app/milwaukee-heated-gear/id6443679661) |
| Vulpés insoles, socks and vests | Vulpés | BLE | vulpés (`com.vulpestech.vulpesmobile`) | Services `ae00` and `1c00`. No messages. [Source](https://www.vulpes-smartwear.com/en/products/smart-heated-insoles) |

## Kitchen

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| ACCU-PROBE Bluetooth Thermometer 70077 | Napoleon / Wolf Steel | Bluetooth, type not stated | Napoleon ACCU-PROBE | [Source](https://napoleonproducts.com/downloads/grills/grill-manuals-europe/N415-0486CE.pdf) |
| CookPerfect Comfort and Comfort 2.0 | CookPerfect / Witt | BLE | CookPerfect / Witt CookPerfect | [Source](https://cookperfect.com/products/cookperfect-comfort) |
| GrillEye GE0001 and GrillEye PRO Plus | G&C / GrillEye | BLE | GrillEye and GrillEye PRO | [Source](https://www.manua.ls/grilleye/ge0001/manual) |
| GrillEye Max | G&C / GrillEye | Bluetooth, type not stated | GrillEye Hyperion | [Source](https://manuals.coolblue.nl/0d/grilleye-max.pdf) |
| SmartConnect Kitchen Scale SC115KS | Escali | BLE | Escali SmartConnect | [Source](https://www.manualslib.com/manual/671652/Escali-Smartconnect-Sc115ks.html) |

## Home and bathroom

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| AXIS Gear shade motor | AXIS | BLE and Zigbee | AXIS | The app uses BLE and smart home hubs use Zigbee. Messages not known. [Source](https://cdn4.sharperimage.com/si/pdf/manuals/207437.pdf) |
| Bluetooth motor shades | Graywind | Bluetooth, type not stated | Graywind (`com.graywind.smarthome`) | Messages not known. [Source](https://www.graywind.com/pages/smart-control-guide) |
| Connected faucets and flushometers | Sloan | Bluetooth, type not stated | SloanConnect (`com.mp.sloanconnect`) | Messages not known. [Source](https://www.sloan.com/products/solutions/sloan-connected-products) |
| Instant Switch IDEV0020 | iDevices | BLE | iDevices Connected | A battery switch that talks straight to an iDevices plug. Messages not known. [Source](https://www.hubbell.com/wiringdevice-kellems/en/products/idevices-instant-switch-pairs-with-idevices-products-only-battery-powered-bluetooth-companion-switch-white/p/20295009) |
| LSPX-102E26 speaker bulb | Sony | Classic | SongPal | Plays as a normal Bluetooth speaker. How the app controls the light is not known. [Source](https://helpguide.sony.net/speaker/lspx-102e26/v1/en/contents/TP0000779773.html) |
| Pulse C01-BR30 speaker bulb | Sengled | Classic | Sengled Pulse (`com.sengled.stspeaker`) | Plays as a normal Bluetooth speaker. How the app controls the light is not known. [Source](https://manuals.coolblue.nl/f4/sengled-pulse-smart-lampen.pdf) |

## Garden, water and cleaning

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| BL-KR battery controller and BL-24 4/6/9/12-station controller | K-Rain | BLE (BL-KR); BL-24 not stated | K-Rain BL | [Source](https://www.krain.com/content/files/images/landingpages/irrigation%20controllers/bl-kr/bl-kr%20instruction%20manual.pdf) |
| BTX1/BTX6/BTX8 and BX Bluetooth timers/controllers | Holman Industries | Bluetooth, type not stated | Holman iGardener | [Source](https://www.holmanindustries.com.au/wp-content/themes/holmanindustries/Manuals/BTX1-Manual.pdf) |
| Drill & Drop Bluetooth profile probe | Sentek Technologies | BLE | Sentek Connect | [Source](https://sentektechnologies.com/products/soil-data-probes/drill-drop-bluetooth/) |
| EasiLife GO 150/250/500 robotic mowers | Flymo | Bluetooth, type not stated | Flymo EasiLife | [Source](https://prod.flymo.gardena-prod.magnolia-platform.com/dam/jcr:88d59a29-3825-4ec5-8fee-5bb3b2e1021e/doc000150011.pdf) |
| eXact iDip 570 photometer part 486107 | Industrial Test Systems / SenSafe | BLE | eXact iDip | [Source](https://sensafe.com/exact-idip-570-photometer/) |
| Miimo HRM1000 robotic lawnmower | Honda | Bluetooth, type not stated | Mii-monitor | [Source](https://cf.hondappsv.com/files/OP/OP000440HME/AW_38772_Honda_Quick%20Start%20Guide_COLOUR_A4_PRINT_V3_Spreads_Web.pdf) |
| PoolLab 2.0 photometer | Water-i.d. | Bluetooth, type not stated | LabCOM | [Source](https://poollab.org/v2/download/user-manual/PoolLab-2-Manual-GB-PT-PL-CZ-AR-CN.pdf) |
| Pulse Multimedia EC/MC Meter METPULSE | Bluelab | Bluetooth, type not stated | Bluelab Pulse | [Source](https://support.bluelab.com/bluelab-pulse-meter-faq) |
| Quest 600/700/800 robotic vacuums including BH70700 | Hoover | Bluetooth, type not stated | Hoover Quest | [Source](https://fccid.io/2AIPV-BH70700/User-Manual/Manual-3101294) |
| Tempus DC 1/2/4/6-station controllers with and without LCD | Toro | Bluetooth, type not stated | Toro Tempus DC | [Source](https://www.toroirrigationsolutions.com.au/homeowner/tempus-dc/) |

## Instruments and weather

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| ADT681A pressure gauges | Additel | Bluetooth, type not stated | Additel Link (`com.additel.AdditelLink`) | Messages not known. [Source](https://additel.com/product-detail.html/681A-wireless-digital-pressure-gauge/) |
| Bluetooth radar level sensors | VEGA | BLE | VEGA Tools (`com.vega.seriennrsuche`) | Each sensor has an access code. Messages not known. [Source](https://www.vega.com/en/company/press/articles/basic-radarsensoren) |
| DFS II-R force gauge | AMETEK Chatillon | Bluetooth, type not stated | None found | The manual documents serial commands, but not how they map to Bluetooth. [Source](https://www.transcat.com/media/pdf/dfsII-R.pdf) |
| HOBO MX data loggers | Onset | BLE | HOBOconnect (`com.onsetcomp.HOBOconnect`) | Messages not known. [Source](https://www.onsetcomp.com/products/data-loggers/mx2301a) |
| Job Link JL3PR/JL3PC/JL3RH/JL3LC/JL3MN probes | Fieldpiece | BLE | Fieldpiece Job Link System | [Source](https://resources.fieldpiece.com/wp-content/uploads/2025/10/Opman-JL3PR-v24.pdf) |
| PosiTector gauges with SmartLink | DeFelsko | BLE | PosiTector (`com.defelsko.positector.app`) | UUIDs are in the app, but what each does is not known. [Source](https://www.defelsko.com/positector-smartlink) |
| SITRANS mobile IQ instruments | Siemens | Bluetooth, type not stated | SITRANS mobile IQ (`com.siemens.sitransmobileiq`) | Messages not known. [Source](https://support.industry.siemens.com/cs/document/109775578/sitrans-mobile-iq?dti=0&lc=en-WW) |
| SmartBlue process instruments | Endress+Hauser | BLE | SmartBlue (`com.endress.smartblue`) | Logs in with CPace, a password-based key exchange. Messages not known. [Source](https://www.endress.com/en/field-instruments-overview/measurement-technologies/SmartBlue-App) |
| Straightpoint BlueLink load cell | Crosby | Bluetooth, type not stated | Crosby HHP (`com.kitocrosby.hhp3`) | Messages not known. [Source](https://kitocrosby.com/product/crosby-straightpoint-bluelink/) |
| TR4A series TR41A/TR42A/TR43A/TR45 | T&D Corporation | BLE | T&D Thermo | [Source](https://tandd.com/news/detail.html?id=645) |
| Ultrasonic Portable Mini CMI1022 and CMI1037 | Calypso Instruments | BLE | Calypso AnemoTracker | [Source](https://www.calypsoinstruments.com/shop/ultrasonic-portable-mini-wind-meter-221) |
| WEATHERmeter including WFANO-02 variants | WeatherFlow-Tempest | BLE | Wind & Weather Meter | [Source](https://tempest.earth/wind-weather-meters/) |

## Tools and vehicles

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| Battery Tracker Plus BTR-3 | Antigravity | BLE | Antigravity (`com.dc.bm7_tracker`) | The package name suggests the BM7 battery monitor family. Not checked. [Source](https://antigravitybatteries.com/products/accessories/battery/chargers/btr3-bluetooth-tracker/) |
| DS2278 barcode scanner | Zebra | Classic (keyboard and serial port) | Not needed | Works as a keyboard or serial port, or with Zebra's SSI messages. [Source](https://www.zebra.com/content/dam/support-dam/en/documentation/unrestricted/guide/product/ds2278-prg-en.pdf) |
| GCY 42 tool module | Bosch Professional | BLE | PRO360 (`com.bosch.pt.pro360.inventory`) | Messages not known. [Source](https://www.bosch-professional.com/gb/en/products/gcy-42-1600A016NH) |
| LINX and Pressure Control | ARB | Bluetooth, type not stated | ARB LINX (`au.com.arb.linx.app`) | Messages not known. [Source](https://www.arb.com.au/linx-vehicle-accessory-interface) |
| One-Key tracking tags | Milwaukee | BLE | One-Key (`com.milwaukeetool.mymilwaukee`) | Broadcast format not known. [Source](https://www.milwaukeetool.com/products/details/one-key-bluetooth-tracking-tag/48-21-2310) |
| S740 barcode scanner | Socket Mobile | Classic (serial port and keyboard) | Not needed | Works as a standard Bluetooth keyboard or serial port. [Source](https://www.socketmobile.com/products/s740) |
| SeekTech SR-24LE line locator | RIDGID | BLE | RIDGIDTrax (`com.ridgid.softwaresolutions.android.geolink.activities`) | Messages not known. [Source](https://www.ridgid.com/us/en/sr-24-le-line-locator-with-bluetooth-and-gps) |
| SG200 Bluetooth gateway SG2-0300 | Balmar | Bluetooth, type not stated | Balmar | Messages not known. [Source](https://balmar.net/product/sg200-bluetooth-gateway/) |

## Access and payment

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| Alta Open standard reader v2 | Avigilon (Openpath) | BLE | Alta Open (`com.openpath.mobile`) | Opening a door needs a credential issued by the site. [Source](https://info.openpath.com/hubfs/documentation/datasheets/openpath-standard-reader-v2.pdf) |
| Card readers from Square and Zettle | Square, Zettle | BLE | The seller's payment app | Encrypted on purpose, and only useful with the seller's service. Not a target. [Source](https://squareup.com/help/us/en/article/5672-accept-payments-with-the-contactless-and-chip-card-reader) |
| Reader Pro 2 | Kisi | BLE and NFC | Kisi (`de.kisi.android`) | Opening a door needs a credential issued by the site. Kisi publishes an SDK. [Source](https://docs.kisi.io/access_control/hardware/readers/) |
| XS4 locks with JustIN Mobile | SALTO | BLE | JustIN Mobile (`com.saltosystems.justin`) | Opening a door needs a credential issued by the site. [Source](https://www.manualslib.com/manual/2937775/Salto-Xs4.html) |

## Media, cameras and toys

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| Geovid Pro and other ballistic binoculars | Leica | Bluetooth, type not stated | Leica Ballistics (`com.leicacamera.leicaballistics.ab`) | Messages not known. [Source](https://leica-camera.com/en-US/sport-optics/leica-ballistics-app) |
| POWERUP 4.0 paper airplane | PowerUp Toys | BLE | POWERUP 4.0 (`com.tailortoys.app.PowerUp4`) | Public code exists only for the older 3.0. [Source](https://www.poweruptoys.com/products/powerup-4-0) |
| SL2 and SL2-S cameras | Leica | BLE and Wi-Fi | Leica FOTOS (`com.leica_camera.app`) | Messages not known. [Source](https://leica-camera.com/sites/default/files/pm-65944-EN_SL2-S.pdf) |
| TQi Link wireless module 6511 | Traxxas | BLE | Traxxas Link (`com.traxxas.traxxaslink`) | Messages not known. [Source](https://traxxas.com/6511-traxxas-link-wireless-bluetooth-module) |
| Ultimate Mobile controller, Xbox edition | 8BitDo | BLE | 8BitDo Ultimate Software (`com.bbitdo.advanceandroidv2`) | Messages of the settings app not known. [Source](https://www.8bitdo.com/ultimate-mobile-gaming-controller-xbox/) |

## Health

Medical devices. Reading a result is a reasonable goal. Controlling treatment is not.

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| Accu-Chek Instant and Aviva Connect | Roche Diabetes Care | BLE | mySugr (`com.mysugr.android.companion`) | [Source](https://www.accu-chek.co.uk/support/instant/faq) |
| AIRE and AIRE 2 | FoodMarble Digestive Health | Bluetooth, type not stated | FoodMarble | [Source](https://support.foodmarble.com/en/article/troubleshooting-aire-2-connection-issues-1s14jk9/) |
| CONTOUR NEXT ONE | Ascensia Diabetes Care | BLE | CONTOUR DIABETES (`com.ascensia.contour.us`) | [Source](https://shop.ascensiadiabetes.com/pages/contour-next-one-ug-pamphlet) |
| Hailie Smartinhaler sensor | Adherium | Bluetooth, type not stated | Hailie (`com.smartinhalerlive`) | Records inhaler use. Format not known. [Source](https://support.hailie.com/hc/en-us/articles/360001269987-Overview-of-the-Hailie-Smartinhaler-sensor) |
| InPen smart insulin pen system | Companion Medical / Medtronic | BLE | InPen system app | [Source](https://www.accessdata.fda.gov/cdrh_docs/pdf16/k160629.pdf) |
| MightySat Rx with Bluetooth LE P/N 9809 and with Bluetooth LE & PVi P/N 9909 | Masimo | Bluetooth, type not stated | Masimo Professional Health | [Source](https://www.masimo.com/products/monitors/spot-check/mightysatrx/) |
| MiniMed 780G with Guardian 4 sensor/transmitter | Medtronic | BLE | MiniMed Mobile | [Source](https://www.fda.gov/medical-devices/recently-approved-devices/minimed-780g-system-p160017s091) |
| NoninConnect Elite 3240, TruO2 OTC 3250, Model 3230, WristOx2 3150 BLE | Nonin Medical | BLE | NoninConnect (`com.nonin.noninconnect`) | [Source](https://www.nonin.com/products/noninconnect-app/) |
| Signia IX, AX and MaX hearing aids | Signia | BLE and Classic | Signia App (`com.signia.rta`), Signia One (`com.wsa.henosis.signia`) | Sound uses ASHA, MFi, LE Audio or Classic, depending on the model. The app has its own BLE link, not mapped. [Source](https://www.signia.net/en-us/support/pairing/) |
| TempTraq TT-100 wearable temperature patch | Blue Spark Technologies | BLE | TempTraq | [Source](https://temptraq.healthcare/technical-specifications/) |
| UT-201BLE-A thermometer | A&D | BLE | A&D Connect (`jp.co.aandd.andconnect`) | Services and pairing not mapped. |

## Sports and fitness

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| APEX Pro Series and APEX Athlete Series GPS pods | STATSports | BLE | APEX Athlete Series / STATSports Academy | [Source](https://pro.statsports.com/apex/) |
| Approach R10 portable launch monitor | Garmin | Bluetooth, type not stated | Garmin Golf / Home Tee Hero | [Source](https://awesome-golf.com/guides/connection/garmin-approach-r10) |
| Blast GEN3 motion sensor for baseball/softball/golf | Blast Motion | BLE | Blast Baseball / Blast Golf / Blast iQ | [Source](https://store.blastmotion.com/store/products/blast-baseball-partner/) |
| BlazePod Standard/Trainer reaction-light pods | BlazePod | BLE | BlazePod (`co.blazepod.blazepod`) | [Source](https://www.blazepod.com/pages/getting-started) |
| Capto Gen 3 putting sensor | Capto Golf | BLE | Capto | [Source](https://www.captogolf.com/en-us/pages/capto-gen-3) |
| FightCamp first-generation and current punch trackers See the [Hykso research note](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/research-notes/hykso-punch-tracker.md). | FightCamp / Hykso | Bluetooth, type not stated | FightCamp | [Source](https://joinfightcamp.com/at-home) |
| FORM Smart Swim 1 and Smart Swim 2 goggles | FORM Athletica | Bluetooth, type not stated | FORM Swim | [Source](https://www.formswim.com/blogs/all/smart-swim-1-smart-swim-2-goggles-comparison) |
| Gym Monster 2 with Bluetooth Ring and Ring Barbell Clip | Speediance | Bluetooth, type not stated | Speediance | [Source](https://speediance.fr/en/products/speediance-gym-monster-2-classic) |
| Hydrow Pro Rower and Hydrow Wave | Hydrow | Bluetooth, type not stated | Hydrow app | [Source](https://hydrow.com/products/rowers/hydrow-rower-shop/) |
| Kabata smart adjustable dumbbells | Kabata Fitness | Bluetooth, type not stated | Kabata | [Source](https://www.kabatafitness.com/tech) |
| MAXPRO SmartConnect portable cable gym | MAXPRO Fitness | Bluetooth, type not stated | MAXPRO | [Source](https://maxprofitness.com/pages/our-technology) |
| Moxy5 muscle-oxygen sensor | Fortiori Design | BLE, ANT+ | Moxy Portal / Moxy app | [Source](https://my.moxymonitor.com/hubfs/Software/Moxy5%20Owners%20Manual-Rev%203.pdf) |
| Playermaker UNO and Playermaker 2.0 foot sensors | Playermaker | Bluetooth, type not stated | Playermaker / CITYPLAY / Playermaker 2.0 | [Source](https://www.playermaker.com/pages/faq) |
| Smart Coach Radar SR1100 | Pocket Radar | Bluetooth, type not stated | Pocket Radar Sports | [Source](https://www.pocketradar.com/pages/pocket-radar-sports-app) |
| Stryd running footpod | Stryd | BLE, ANT+ | Stryd | [Source](https://www.stryd.com/us/en/features/running-health) |
| Swing Caddie SC300i and SC4 / SC4 Pro | Voice Caddie | Bluetooth, type not stated | MySwingCaddie / VoiceCaddie S | [Source](https://voicecaddie.com/pages/faq) |
| Unitree PUMP portable resistance trainer | Unitree Robotics | Bluetooth, type not stated | Fitness PUMP | [Source](https://unitreefitness.com/pages/faq) |

## Cycling, outdoors and mobility

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| Aventura 2 and Trail 2 / Trail 2 Bike | TwoNav / CompeGPS | Bluetooth, type not stated | TwoNav Link | [Source](https://www.twonav.com/en/software/link) |
| Carve, X-Sport and Freeride electric jetboards | Radinn | BLE | Radinn app | [Source](https://www.nordicsemi.com/Nordic-news/2023/07/Radinn-jetboards-employ-the-nRF52840-SoC-to-provide-wireless-connectivity) |
| EON Core and EON Steel | Suunto | BLE | Suunto app (`com.stt.android.suunto`) | [Source](https://ns.suunto.com/Manuals/EONCore/Userguides/Suunto_EONCore_UserGuide_EN.pdf) |
| FAZUA Ride 50 and Ride 60 drive systems | FAZUA | BLE, ANT+ | FAZUA App / Rider App | [Source](https://fazua.com/en/products/app-connectivity/) |
| Gogoro 1/2/3 Series Smartscooter with iQ System | Gogoro | BLE | Gogoro App | [Source](https://www.gogoro.com/smartscooter/devices-compatibility/) |
| GPSMAP 66i | Garmin | Bluetooth, type not stated | Garmin Explore / Garmin Messenger | [Source](https://garmin.jo/product/outdoor-recreation/handheld/gpsmap-series/gpsmap-66i/) |
| inReach Mini 2 | Garmin | BLE, ANT+ | Garmin Explore | [Source](https://www8.garmin.com/marine/PDF/master.pdf) |
| L508 Radar Tail Light | Magene | Bluetooth, type not stated | Magene Utility | [Source](https://www.magene.com/en/bike-lights/55-l508-radar-tail-light.html) |
| Mega XL and Mega C GPS computers | Lezyne | BLE, ANT+ | Lezyne GPS Ally / GPS Ally+ | [Source](https://ride.lezyne.com/pages/lezyne-gps-ecosystem) |
| Mellow Drive modular electric skateboard drive | Mellow Boards | Bluetooth, type not stated | Mellow app | [Source](https://www.mellowboards.com/en/the-safest-electric-skateboard/) |
| Moonwalkers Dusk powered shoes | Shift Robotics | Bluetooth, type not stated | Shift Robotics (`com.shiftrobotics.android`) | [Source](https://shiftrobotics.io/products/moonwalkers-dusk) |
| NAVEE S65 and V40 electric scooters | NAVEE | Bluetooth, type not stated | NAVEE | [Source](https://service.naveetech.com/wp-content/uploads/2026/03/NAVEE-Elecitric-Scooter-S65-User-Manual.pdf) |
| Oceanic Geo 4.0 and Aqua Lung i470TC | Huish Outdoors / Aqua Lung | BLE | DiverLog+ | [Source](https://www.huishoutdoors.com/wp-content/uploads/2019/03/Geo-4.0-Manual.pdf) |
| PRECISION 3 and PRECISION 3+ / 3+ PRO power meters | 4iiii Innovations | BLE, ANT+ | 4iiii | [Source](https://4iiii.com/manuals-guides/) |
| Rider 750 / 750 SE / 650 GPS cycle computers | Bryton | BLE, ANT+ | Bryton Active | [Source](https://global.brytonsport.com/blogs/news/bryton-rider750-launch) |
| Sirius and Sirius L dive computers | Mares | BLE | Mares / MySSI | [Source](https://www.mares.com/product/sirius-414145) |
| Stages Power meters including Gen 3 / PRECISION 3+ compatible ranges See the [Stages research note](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/research-notes/stages-power-meter.md). | Stages Cycling / SPIA | BLE, ANT+ | Stages Cycling / Stages Power | [Source](https://stagescycling.com/en_us/product/power-meters) |
| TQ-HPR50 drive with HPR Display V01 / Remote V02 | TQ-Group | Bluetooth, type not stated | TQ E-Bike / Trek Connect | [Source](https://www.tq-ebike.com/fileadmin/assets/tq-ebike/downloads/manuals/Display/HPR50_DisplayV01_Remote_BHEN_Rev0201_Web.pdf) |

## Other

| Product | Maker | Radio | App | What is known |
|---|---|---|---|---|
| eufy Security cameras | Anker | BLE | eufy Security (`com.oceanwing.battery.cam`) | Bluetooth service numbers only. |
| MRCOOL SmartHVAC controllers | Cielo / MRCOOL | BLE | MRCOOL SmartHVAC (`com.smarthvac`) | Bluetooth is for setup only; control goes through the cloud. |
| RYVFit RYV-1 smart helmet | RyvFit | Bluetooth, type not stated | `com.ryvfit.app` | The app could not be obtained. FCC ID 2BV8K-RYV-1. [Source](https://fccid.io/2BV8K-RYV-1) |
