# Custom Firmware You Can Load Yourself

Third-party firmware can fix what a maker never will: a dead cloud service, a
missing mode, a menu nobody can use. This page lists the projects, says which
exact hardware each one is for, and links to the people who make it. Radios
come first, and [everything else](#everything-that-isnt-a-radio) follows.

Links were checked on 2026-12-23. **Nobody on this project has flashed any of
it**, so what a build does is its author's description, not our test result. To
open a radio's transmit range without changing its firmware, see
[MARS/CAP Mods and Transmit Unlocks](mars-cap-mods.md).

## Before you flash anything

1. **Match the exact hardware, not the name on the front.** Makers change the
   processor and keep the case and the name. A build for one often will not
   start on the other.
2. **Back up first.** On a radio that means the codeplug (channels and
   settings) *and* the calibration data. Calibration is measured at the factory
   for your unit. Nobody else's copy will do, and no download brings it back.
3. **Find the way back before you leave.** Some of these cannot be undone, and
   the tables say which.
4. **Start with a full battery and a cable you trust,** and leave the radio
   alone until it finishes.
5. **A GMRS, FRS, MURS or CB radio can lose its approval.** In the US, adding
   transmit frequencies to one
   [ends its certification](https://www.law.cornell.edu/cfr/text/47/95.337).

The words after each name say what you are trusting, and when the project last
changed:

- **Open source**: the code is published under an open licence.
- **Source published**: you can read the code, but the licence restricts it or
  is missing.
- **Patch**: changes applied to the maker's own firmware file.
- **Closed**: a finished file with no source.
- **Maker**: the manufacturer's own firmware.

## Transmit limits: read this first

!!! danger "Emergency or authorised MARS/CAP use only"
    Unlocking transmit does **not** give you permission to transmit. Outside the
    bands your own licence covers, do not key up unless one of these is true:

    1. **It is a real emergency.** Someone's life is in immediate danger and
       normal communications are down, as after a major earthquake. The US
       amateur rules then set aside their own band, mode and power limits
       (47 CFR 97.403 and 97.405). If a phone works, call 911 or your local
       emergency number instead.
    2. **You hold current authority for that exact frequency**, such as a MARS
       assignment, and the programme accepts your radio. Being a MARS or CAP
       member is not enough by itself. The US permission to use modified ham
       gear covers HF only, on MARS and SHARES networks, and CAP requires radios
       that meet federal (NTIA) standards.

    A test, a drill, a radio check and curiosity do not count. These frequencies
    carry police, fire, ambulance, aircraft, marine and military traffic, and
    your signal can bury a call for help. In the US, wilful unlicensed
    transmission is a federal crime (47 U.S.C. 301 and 501), and the FCC fined a
    licensed ham $34,000 for breaking in on a wildfire crew's channel, although
    they said they were trying to help. Test into a dummy load, and lock the
    range again when you are done.

Some custom firmware arrives with a wider transmit range than the radio had, and
some arrives with no limit at all. The **Transmit limit** column uses these
words:

- **Fixed**: the project sets the bands and gives no way to widen them. They can
  still be wider than your licence.
- **Locked**: limited as installed. The setting named in the row opens it.
- **No limit**: it transmits wherever the radio can tune, from the first
  switch-on. Set a limit before you touch PTT.
- **Not stated**: the project does not say. Treat it as having no limit.

Opening one of these settings is a MARS/CAP mod done in software, so the same
rules apply. See [when you may transmit](mars-cap-mods.md#when-you-may-transmit)
and [the emergency option](mars-cap-mods.md#the-emergency-option). All ranges
are in MHz.

## Quansheng UV-K5, UV-K6, UV-5R Plus and UV-K1

These are popular radios to modify and easy to break, because the same case has
been sold with three different processors. **Find out which one you have first.**
Take the battery off and look underneath. Newer boards are marked V2 or V3, and
the original has no mark ([K5TOOL](https://github.com/qrp73/K5TOOL) explains
this and carries recovery files for all three).

| Marking | Processor | Use only |
|---|---|---|
| None (V1) | DP32G030 | builds listed as V1 below |
| V2 | PY32F030 | builds listed as V2 below |
| V3, and every UV-K1 | PY32F071 | builds listed as V3 below |

Hold PTT while switching on to start flash mode. Save the settings memory first
with [k5prog](https://github.com/sq5bpf/k5prog) or K5TOOL.

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#transmit-limits-read-this-first) before you key up.

| Firmware | Hardware | Check first | Transmit limit |
|---|---|---|---|
| [F4HWN Fusion](https://github.com/armel/uv-k1-k5v3-firmware-custom) (open source, v8.0.0, Dec 2026) | V3 and UV-K1 | Run RESET ALL after flashing. Never load a settings file from another version. [Browser flasher](https://armel.github.io/uvstudio/) | **Locked** by `F Lock` |
| [F4HWN for V2](https://github.com/muzkr/uv-k5-firmware-custom) (open source, Dec 2025) | V2 only | | **Locked** by `F Lock` |
| [F4HWN 4.x](https://github.com/armel/uv-k5-firmware-custom) (open source, Mar 2026) | V1 | | **Locked** by `F Lock` |
| [egzumer](https://github.com/egzumer/uv-k5-firmware-custom) (open source, Aug 2024) | V1 | F4HWN is built on it, and is newer | **Locked** by `F Lock` |
| [Dondji](https://github.com/EthanYan6/Dondji) (open source, Oct 2026) | V3 and UV-K1 | | Not stated |
| [TA1JS](https://github.com/bcanata/uv-k5-firmware-ta1js) for APRS (open source, Nov 2026) | V1, going by its source code | It will not transmit until you enter a callsign | **Locked** to Turkey's ham bands in the file named `amateur`. The one named `allband` drops that limit |
| [losehu](https://github.com/losehu/uv-k5-firmware-custom) (open source, Oct 2026) | V1, going by its source code | Builds ending in K, EK, H or HS need a bigger memory chip soldered in. The page is in Chinese | **Locked** by `F Lock`, going by its source code |
| [uvk5cec](https://github.com/phdlee/uvk5cec) (open source, Sep 2026) | V1, going by its source code | Its author calls it experimental | **Locked** by `F Lock`, going by its source code |

**About `F Lock`.** On egzumer and F4HWN it is in a hidden menu: hold PTT and
side button 1 while switching on.

- **The normal setting already reaches past the ham bands.** With nothing else
  stored, egzumer and F4HWN Fusion use `DEFAULT+`, which allows 137–174 and
  400–470. Choose `FCC HAM`, or your country's ham setting, before you transmit.
- **`DISABLE ALL`** turns transmit off. It suits a radio used only to listen.
- **`UNLOCK ALL`** allows every band. egzumer wants it picked 10 times, and F4HWN
  three. Both projects call transmitting there untested and for research only,
  and say to use a dummy load
  ([egzumer](https://github.com/egzumer/uv-k5-firmware-custom/wiki/Radio-operation),
  [F4HWN](https://github.com/armel/uv-k5-firmware-custom/wiki/Radio-operation)).

The factory firmware has a lock of its own, which
[CHIRP can change](mars-cap-mods.md#baofeng-anytone-tyt-and-other-software-unlocks).

## DMR and digital voice radios

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#transmit-limits-read-this-first) before you key up.

| Firmware | Radios | Check first | Way back | Transmit limit |
|---|---|---|---|---|
| [OpenGD77](https://www.opengd77.com/downloads/releases/) (source published, no commercial use, R20260131) | Radioddity GD-77; Baofeng DM-1801, RD-5R; TYT MD-UV380, MD-2017, MD-9600; Baofeng DM-1701; Retevis RT3S, RT82, RT84, RT90 | Not the 2022 version of the DM-1801. The 10 W MD-UV380 and each MD-9600 version have their own file | Stock can usually go back. Save the calibration first, as [the guide](https://github.com/LibreDMR/OpenGD77_UserGuide/blob/master/OpenGD77_User_Guide.md) shows | **Locked** to 144–148, 222–225 and 420–450. `Band Limits` set to `OFF` opens it |
| [RadioFoundry](https://radiofoundry.org/) (open source, beta, Dec 2026) | DM-32UV, DM-1701, DM-1801 Pro, MD-380, MD-390, MD-UV380, MD-UV390, MD-9600, RT10 and [others](https://radiofoundry.org/docs/user/23-radios.html) | On the MD-UV390 Plus, read the label for 5 W or 10 W. The radio cannot tell, and the files differ | It saves everything first, and stock can go back. The RT10 goes back only from that backup | **Fixed** to the radio's rated bands |
| [OpenRTX](https://openrtx.org) (open source, Dec 2026) | MD-380, MD-390, MD-UV380, MD-UV390, GD-77, DM-1801, DM-1701, CS7000-M17 | No DMR on any radio. M17 needs a hardware change on all but the CS7000 | Flash the original firmware | **No limit** beyond what the hardware tunes, going by its source code |
| [WaveX DM-32](https://github.com/uv32-wavex/wavex-dm32) (open source, v1.7, Dec 2026) | Baofeng DM-32UV | [Newer boards use a different chip](https://github.com/M7OCM/DM-32UV), and the project does not say which it covers | Stock can go back. Use its backup page first | **Locked** to 144–148, 420–450 and GMRS. A wider build needs a disclaimer accepted |
| [OpenDMR](https://github.com/va3bpf/OpenDMR) (source published, no commercial use, Dec 2026) | Baofeng DM-32, DM-32UV | An early project | Save both memory chips first: they hold your calibration | Not stated |
| [OpenGD77 for the DM-32](https://radio.xreflector.es/index.php/2026/07/06/opengd77-ya-incorpora-soporte-para-el-baofeng-dm-32/) (experimental, Jul 2026) | Baofeng DM-32, UV008 | Its authors say it has bugs. The page is in Spanish | Flash Baofeng's firmware. Save both memory chips first | Not stated |
| [TA8BMO All Mode](https://github.com/TA8BMO/OpenGD77-TA8BMO) (closed for now, Dec 2026) | MD-UV390 Plus 10 W, MD-UV380, MD-UV390, DM-1701 | One file per model. Never transmit with the cable attached | Flash official OpenGD77 | Not stated |
| [md380tools](https://github.com/travisgoodspeed/md380tools) (patch, Nov 2026) | MD-380, MD-390, RT3, RT8 | Radios with and without GPS need different files. Not for the MD-2017 or MD-UV380 | None described | Not stated |
| [MM9PDY](https://github.com/pskillen/mm9pdy-firmware) (patch, Dec 2026) | AnyTone AT-D890UV, AT-778UV; Retevis RT95; Baofeng DM-32UV, UV-5R Mini | You supply the maker's file, and it refuses one that does not match | The same tool puts stock back | Not stated |
| [D868UV-Enhanced](https://github.com/K4RJM/D868UV-Enhanced) (closed, Dec 2026) | AnyTone AT-D868UV, hardware 1.1 | Any other hardware may not start | Keep AnyTone's file | Not stated |
| [REFW](https://refw-4d.duckdns.org/) (closed) | Radtel RT-4D, English version, with DMR firmware 1.2.0.28 or later | From Beta 43 it needs a verified callsign and a code made for your radio | Save the memory chip first: it holds your calibration | Not stated |
| [OpenD74](https://github.com/cspencer49519/OpenD74) (patch, Dec 2026) | Kenwood TH-D74A | Tested on one radio. You supply Kenwood's updater | `python3 install.py --stock` | Not stated |

Do not flash [AT-D878 Open Firmware](https://github.com/fatihatci42/AT-D878-Open-Firmware)
or [D890UV-CFW](https://github.com/theint3rn/D890UV-CFW) yet. Their own pages
say neither has been proven on a real radio.

## FM handhelds

**A classic Baofeng cannot be reflashed.** The UV-5R, UV-82, original BF-F8HP
([Miklor](https://www.miklor.com/UV5R/UV5R-FAQ.php)) and BF-888S
([Miklor](https://www.miklor.com/BF888/888-FAQ.php)) use a chip that is written
once, at the factory. The Baofengs below only share part of the name. On several
of them, holding 8 while switching on shows which board you have. If the code
does not match, do not flash it.

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#transmit-limits-read-this-first) before you key up.

| Firmware | Radios | Check first | Way back | Transmit limit |
|---|---|---|---|---|
| [td-h3-fw](https://github.com/limehawk/td-h3-fw) (open source, Dec 2026) | TIDRADIO TD-H3 | Not the TD-H3 Plus | It saves a backup, and stock can go back | **Fixed** to the services on in `TX BANDS`: ham and GMRS to start with. A receive-only build exists |
| [nicFW 2.5](https://github.com/nicsure/nicFW_H3_2.5) (source published, archived 2025) | TIDRADIO TD-H3 | Old guides point to nicsure.co.uk, which is dead | Not stated | Not stated |
| [nicFW880](https://github.com/nicsure/RMS880) (source not stated, Oct 2026) | Radtel RT-880, iRadio UV-98 | Serial numbers below 300 need the UV-98 setting | Stock can go back. Save the storage chip straight after the first start | **No limit** outside the slots of its [`Band Plan`](https://github.com/nicsure/RMS880/wiki/Band-Plan-Menu). A slot set to `N/T` blocks transmit |
| [Ferrite](https://ferritefw.dev/) (source published, non-commercial, Dec 2026) | Radtel RT-950 Pro | Not the plain RT-950. Young project, with a new release every day or two | It forces a full backup. Keep the maker's file | **Locked** to your `Region`'s ham bands. `Extend TX`, off by default and behind a warning, opens it |
| [OEFW](https://github.com/OEFW-community/RT-890-custom-firmware) (open source, Nov 2026) and [mono890](https://github.com/M7OCM/mono890) (open source, Oct 2026) | Radtel RT-890 | Board 2.1Q needs its own mono890 file | Save the memory chip first: it holds your calibration | Not stated. The only control is a switch that turns transmit off |
| [Open-UV5R-Mini](https://github.com/MegaTheLEGEND/Open-UV5R-Mini) (source published, not for sale, Dec 2026) | Baofeng UV-5R Mini | `NRF` and `NRFB` boards need different files | Save the whole memory first | **Locked** to the ham bands. `TX LOCK`, in a menu that shows when you switch on with `=` held, opens it |
| [UV-5R Mini mod](https://github.com/jakegarrett13-afk/UV-5R_MINI_RADIO_MOD) (source published, Dec 2026) | Baofeng UV-5R Mini, `NRFB` with firmware V0.05 | No other board or version | Only if you have Baofeng's V0.05 file | Not stated. It has a `TX LOCK` setting |
| [UV-5RM mod](https://github.com/jakegarrett13-afk/UV-5RM-Radio-Mod) (open source, Dec 2026) | Baofeng UV-5RM showing `5RHNRFB-YP07` | CHIRP stops working | **None** | **No limit** until you change `FLOCK` from `UNLOCK` to a ham setting such as `FCC HAM` |
| [UV-5RM Plus mod](https://github.com/jakegarrett13-afk/UV-5RM-PLUS-Radio-Mod) (open source, Dec 2026) | Baofeng UV-5RM Plus showing `5RHNRF` | Tried on only a few radios | **None** | **No limit** until you change `FLOCK` |
| [UV-5RH Pro mod](https://github.com/jakegarrett13-afk/UV-5RH-PRO-RADIO-MOD) (open source, Dec 2026) | Baofeng UV-5RH Pro with the BK4829 radio chip | Not for the BK4819 chip, found in hardware v1_0_4 | **None** | **No limit** until you change `FLOCK` |
| [UV-21R mod](https://github.com/Pyrodrifter/UV-21R-Radio-Mod) (open source, Dec 2026) | Baofeng UV-21R showing `UV21NRF` | Not the UV-21R V2. Versions up to 1.0.2 could transmit on part of the aircraft band | **None** | **No limit** inside 137–174, 220–225 and 400–520. `FLOCK` narrows it |
| [WaveX UV-32](https://github.com/uv32-wavex/wavex-uv32) (open source, v9.2, Dec 2026) | Baofeng UV-32 | The UV-32 Pro is not mentioned | **None** | **Locked** to 144–148, 222–225, 420–450 and GMRS. `Wide` opens the factory range, behind disclaimers |

## Hotspots, kits and converted radios

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#transmit-limits-read-this-first) before you key up.

| Firmware | Hardware | Check first | Transmit limit |
|---|---|---|---|
| [MMDVM_HS](https://github.com/juribeparada/MMDVM_HS) (open source, Dec 2026) | ZUMspot, MMDVM_HS_Hat, Nano hotSPOT and similar | Boards have a 14.7456 or a 12.288 MHz crystal, and need the matching build | **Locked** when it is built, to 144–148, 219–225, 420–475 and 842–950, less the satellite segments. Two options in [`Config.h`](https://github.com/juribeparada/MMDVM_HS/blob/master/Config.h) remove that |
| [MMDVM](https://github.com/g4klx/MMDVM) (open source, Dec 2026) | Modem boards wired to a radio | You build it from source | Not stated. The radio it is wired to decides |
| [kv4p HT](https://kv4p.com) ([open source](https://github.com/VanceVagell/kv4p-ht), Dec 2026) | Its own 1 W board, run from an Android phone | The flasher asks for your board version and band | **Locked** to 144–148 on the 2 m board. The app's settings change it |
| [MC70](http://mc70.stus-disco.de) ([open source](https://github.com/dg1yfe/mc70), Oct 2026) | Motorola MC micro, EVA5 and EVA9 boards | Not the EZA9 board. The radio has to be realigned. Keep the original chip | Not stated |
| [PRM80](https://github.com/f4fez/prm80) (open source, Apr 2021) | Philips PRM8060 and PRM8070 | Never the PRM8010 or PRM8020 | Not stated |
| [RS41ng](https://github.com/mikaelnousiainen/RS41ng) (open source, Jul 2026) and [rs41-nfw](https://github.com/Nevvman18/rs41-nfw) (source published, Jul 2026) | Vaisala RS41 weather balloon transmitters, reused as ham beacons | The build has to match the processor. They transmit by themselves, so set your callsign and a legal frequency first | Not stated |

## HF and QRP radios

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#transmit-limits-read-this-first) before you key up.

| Firmware | Radios | Check first | Way back | Transmit limit |
|---|---|---|---|---|
| [OpenX6100](https://github.com/OpenX6100/x6100_gui) (open source, Dec 2026) | Xiegu X6100 | Runs from an SD card. Slow cards can freeze | Take the card out | Not stated |
| [x6200_gui](https://github.com/gdyuldin/x6200_gui) (open source, Dec 2026) | Xiegu X6200 | Runs from an SD card | Take the card out | Not stated |
| [OpenX6X00](https://github.com/Guru-RF/OpenX6X00) (open source, Dec 2026) | Xiegu X6100 and X6200, separate files | Your base firmware has to be on [its list](https://openx6x00.org/) | Keep the original card | **Locked** to the ham bands since v0.3.9. `TX outside ham bands` opens it. **Versions up to 0.3.8 transmitted anywhere from 0.1 to 55** |
| [X6100 Link](https://github.com/IU1WXY/X6100-IU1WXY) (closed since v0.128, Nov 2026) | Xiegu X6100 | Writing the card erases it | Not stated | Not stated |
| [x6200_bb_fw](https://github.com/gdyuldin/x6200_bb_fw) (open source, Dec 2026) | Xiegu X6200 base board | Transmits only on board versions 0 and 1 | The stock file stays on the radio | Not stated |
| [x6100_base_patch](https://github.com/gdyuldin/x6100_base_patch) (patch, Nov 2026) | Xiegu X6100 base board | Two base versions only, each with its own file | Flash the stock file the same way | Not stated |
| [x6100-fw-mangler](https://github.com/j0ju/x6100-fw-mangler) (patch, Dec 2024) | Xiegu X6100 | Do not pass on what you build. It contains Xiegu's files | Take the card out | **Locked** to the ham bands. `fullband-tx` set to `enable` opens it |
| [UHSDR](https://github.com/df8oe/UHSDR) (open source, May 2023) | mcHF 0.4 to 0.7, OVI40 | [Not the mcHF 0.8](https://github.com/df8oe/UHSDR/wiki/Supported-Hardware), and not the eBay and Amazon copies | Not stated | Default not stated. `TX on Out-Of-Band Freq.` is for a dummy load only, never an antenna, the project says |
| [usdx](https://github.com/threeme3/usdx) (source published, Oct 2025) and [uSDXOpen](https://github.com/GW8RDI/uSDXOpen) (open source, Aug 2025) | uSDX kits, and the clones uSDXOpen names | uSDXOpen has one build per front panel | Not stated | Not stated |
| [(tr)uSDX](https://dl2man.de/3b-trusdx-firmware/) (closed, from its designers) | Genuine (tr)uSDX | The black "NanoRig" copies are blocked. Write down menus 8.2, 8.3, 8.6 and 8.7 first, because an update erases them | Not stated | Not stated |
| [CEC](https://github.com/phdlee/ubitx) (open source, Jul 2022) | uBITX V2 to V5 | For unmodified boards. Save the settings first | Load the factory sketch again | **Locked** to the ham bands of region 1 to start with. Its uBITX Manager program changes that |
| [ubitxv6](https://github.com/reedbn/ubitxv6) (open source, Jan 2023) | uBITX V6 | It only just fits the chip, and some Arduino versions build it too large | Not stated | Not stated |
| [zbitxre](https://github.com/afarhan/zbitxre) (maker, open source, Dec 2026) | zBitx | Save the panel firmware first | Not stated | Not stated |
| [jeSDR](https://github.com/drexjj/jeSDR) (closed, Dec 2026) | sBitx | Writing erases the card, so use a spare | Put the old card back | Not stated |

These have only the maker's own firmware: QRP Labs
[QMX](https://www.qrp-labs.com/qmx.html),
[QDX](https://www.qrp-labs.com/qdx.html) and
[QCX](https://www.qrp-labs.com/qcx/qcxfirmware.html); and the
[Xiegu G90 and G106](https://xiegu.eu/downloads/), for which there is an
[open-source loader](https://github.com/DaleFarnsworth/g90updatefw). The QMX
has a `Band limits` setting
([manual](https://www.qrp-labs.com/images/qmx/manuals/operation_1_04_004.pdf),
page 68). It starts at `ITU Region 2`, and `None` removes the limit. On the
G106, xiegu.eu warns that updating to version 1.4 undoes a transmit extension
done earlier.

## Software-defined radios

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#transmit-limits-read-this-first) before you key up.

| Firmware | Hardware | Check first | Way back | Transmit limit |
|---|---|---|---|---|
| [PortaPack Mayhem](https://github.com/portapack-mayhem/mayhem-firmware) (open source, Dec 2026) | HackRF with a PortaPack | [Not the H3, H3 mini or "H2 Plus"](https://github.com/portapack-mayhem/mayhem-firmware/wiki/PortaPack-Versions). The SD card files have to match the version | [Flash HackRF's own firmware](https://hackrf.readthedocs.io/en/latest/updating_firmware.html) | **No limit** that we could find. `TX Limit` only turns transmit off or caps the gain |
| [plutosdr-fw](https://github.com/analogdevicesinc/plutosdr-fw) (maker, Dec 2026) | ADALM-Pluto | Eject the drive before you unplug it | It is the stock firmware | **No limit** inside what it tunes: 325–3800, or 70–6000 after [a change the maker documents](https://wiki.analog.com/university/tools/pluto/users/customizing) for early units |
| [Tezuka](https://github.com/F5OEO/tezuka_fw) (open source, Nov 2026) | Pluto clones, such as the PlutoPlus, Antsdr and LibreSDR | **Never use the usual `.frm` file on a clone.** The project says it can kill the board. Use the SD card files | Not stated | Not stated |

## LoRa, mesh and APRS boards

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#transmit-limits-read-this-first) before you key up.

| Firmware | Boards | Check first | Transmit limit |
|---|---|---|---|
| [Meshtastic](https://github.com/meshtastic/firmware) (open source, Dec 2026) | [Its device list](https://meshtastic.org/docs/hardware/devices/) | Never power it without an antenna | **Locked** until you set [`lora.region`](https://meshtastic.org/docs/configuration/radio/lora/). `override_frequency` can take it out of band |
| [MeshCore](https://github.com/meshcore-dev/MeshCore) (open source, Dec 2026) | [The boards its flasher offers](https://flasher.meshcore.io) | [Set a legal frequency and change the admin password](https://docs.meshcore.io/faq/) first. Too high a power setting can kill some boards | Not stated. You choose the frequency |
| [RNode](https://github.com/markqvist/RNode_Firmware) (open source, Sep 2026) and [RNode CE](https://github.com/liberatedsystems/RNode_Firmware_CE) (open source, Aug 2026) | Listed in each README | | Not stated |
| [LoRa APRS Tracker](https://github.com/richonguzman/LoRa_APRS_Tracker) and [LoRa APRS iGate](https://github.com/richonguzman/LoRa_APRS_iGate) (open source, Dec 2026) | [Tracker boards](https://github.com/richonguzman/LoRa_APRS_Tracker/wiki/1000.-Supported-Boards-and-Buying-Links), [iGate boards](https://github.com/richonguzman/LoRa_APRS_iGate/wiki/Supported-Boards-and-Buying-Links) | APRS on the ham bands needs a ham licence. Flash the firmware and the file system | Not stated. You choose the frequency and power |

## RC transmitters

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#transmit-limits-read-this-first) before you key up.

| Firmware | Hardware | Check first | Transmit limit |
|---|---|---|---|
| [EdgeTX](https://github.com/EdgeTX/edgetx) (open source, Dec 2026) | [Its radio list](https://edgetx.org/supportedradios/) | Older radios with an STM32F2 chip stop at version 2.11.9. The SD card has to match | Not stated. The radio module has its own firmware |
| [ExpressLRS](https://github.com/ExpressLRS/ExpressLRS) (open source, Dec 2026) | [Its hardware list](https://www.expresslrs.org/hardware/hardware-selection/) | Use a binding phrase of your own. Anyone with the same one can fly your model | **Locked** when it is built, to [the region you choose](https://www.expresslrs.org/software/user-defines/). `UNLOCK_HIGHER_POWER` raises the power, and can burn out the module |
| [Multiprotocol module](https://github.com/pascallanger/DIY-Multiprotocol-TX-Module) (open source, Dec 2026) | [Its module list](https://www.multi-module.org/basics/module-hardware) | Not the Vantac MPM Lite or the URUAV TMX5 | Not stated |
| [Deviation](https://github.com/DeviationTX/deviation) (open source, Feb 2026) | Walkera Devo 7e and others | | Not stated |
| [FreedomTX](https://github.com/tbs-fpv/freedomtx) (maker, open source, Jul 2026) | TBS radios | | Not stated |

[OpenTX](https://github.com/opentx/opentx) has had no release since April 2022.
EdgeTX grew out of it.

## Flipper Zero

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#transmit-limits-read-this-first) before you key up.

| Firmware | Transmit limit |
|---|---|
| [Official](https://github.com/flipperdevices/flipperzero-firmware) (maker, open source, Dec 2026) | **Fixed** to [your region's bands](https://docs.flipper.net/zero/sub-ghz/frequencies) |
| [Unleashed](https://github.com/DarkFlippers/unleashed-firmware) (open source, Dec 2026) | **No limit** by region. A [settings file](https://github.com/DarkFlippers/unleashed-firmware/blob/dev/documentation/DangerousSettings.md) widens the tuning too, and the project warns that this can damage the hardware |
| [Momentum](https://github.com/Next-Flip/Momentum-Firmware) (open source, Aug 2026) | `SubGHz Bypass Region Lock` opens it. Default not stated |
| [RogueMaster](https://github.com/RogueMaster/flipperzero-firmware-wPlugins) (open source, Dec 2026) | **Locked** to your region. The `CFW Settings` app opens it |

The maker's [recovery page](https://docs.flipper.net/zero/basics/firmware-update/firmware-recovery)
shows how to put the official firmware back with qFlipper. Xtreme, another
firmware you may see named, is archived.

## Receivers and test gear

Nothing here is a transmitter, so there is no transmit column.

| Firmware | Hardware | Check first |
|---|---|---|
| [ats20_ats_ex](https://github.com/goshante/ats20_ats_ex) (open source, May 2025) | ATS-20 receivers | Save the old firmware first |
| [ats-mini](https://github.com/esp32-si4732/ats-mini) (open source, Dec 2026) | ATS Mini receivers | The OSPI and QSPI builds are for different memory chips. Save the old firmware first |
| Several, compared by [N9EWO](https://www.qsl.net/n9ewo/ats25.html) | ATS-25 receivers | Many makers and several versions, some of them paid |
| [TEF6686_ESP32](https://github.com/PE5PVB/TEF6686_ESP32) (open source, Dec 2026) | TEF6686 FM receivers | Settings reset after an update |
| [NanoVNA-D](https://github.com/DiSlord/NanoVNA-D) (source published, Jul 2026) | NanoVNA-H and NanoVNA-H4 | Never swap the H and H4 files |
| [NanoVNA-H](https://github.com/hugen79/NanoVNA-H) (source published, Dec 2026) | NanoVNA-H and NanoVNA-H4 | Three builds, for three clock chips: SI, MS and ZK |
| [NanoRFE](https://nanorfe.com/nanovna-firmware.html) (maker) | NanoVNA V2, V2 Plus, V2 Plus4 | No support for the LiteVNA or SAA-2N |
| [tinySA](https://tinysa.org/wiki/pmwiki.php?n=Main.UpdatingTheFirmware) (maker) | tinySA and tinySA Ultra, separate files | Run the self-test before you update. Some clones hide a failed one |

## Radios with no third-party firmware we could find

- The classic Baofeng UV-5R family, because the chip cannot be rewritten
- Xiegu G90. A [research project](https://github.com/OpenHamradioFirmware/G90Tools)
  warns that unlocking the chip erases the radio
- QRP Labs QMX, QDX and QCX
- Malahit receivers. Use only
  [the maker's file for your exact model](https://malahiteam.com/en/documentation/)
- Wouxun radios
- AnyTone AT-D878UV, apart from the untested project above and RadioFoundry's
  work in progress

## Everything that isn't a radio

!!! danger "Mains power, heat and vehicles"
    - **Never open or serial-flash a mains device while it is plugged in.**
      Plugs, switches, bulbs, relays and chargers carry mains voltage on the
      board, often with no isolation from the flashing pins. Unplug it from
      the wall first and power the chip only from your 3.3 V USB-serial
      adapter. Close the case before you plug it back in.
    - **3D-printer firmware must keep thermal-runaway protection on.** It is
      what turns off a heater whose thermistor has fallen out or failed;
      without it a printer can set itself on fire. Leave it enabled in any
      build or configuration you make, and test it.
    - **EVSE, oven, thermostat and heating firmware controls loads that can
      start a fire** or leave a home without heat. Replacement firmware takes
      over the limits the stock firmware enforced; check them before you
      leave the device unattended.
    - **Raising e-bike or scooter speed or power limits** can make the vehicle
      illegal to ride on public roads and paths, and can overload the battery,
      motor and controller beyond what they were built for.

The same rules apply: match the exact model and board, and know the way back
before you start. Where this repository has a page for the device, it is
linked.

### Plugs, bulbs, switches and sensors

| Device | Firmware | Check first |
|---|---|---|
| ESP8266 and ESP32 plugs, bulbs, relays | [Tasmota](https://tasmota.github.io/docs/) ([web installer](https://tasmota.github.io/install/)) or [ESPHome](https://esphome.io/) ([web installer](https://web.esphome.io/)); see [ESPHome devices](devices/esphome-device.md) | Look the model up in the [Tasmota template list](https://templates.blakadder.com/) or the [ESPHome device list](https://devices.esphome.io/) |
| Tuya devices with Beken, Realtek and similar chips | [OpenBeken](https://github.com/openshwprojects/OpenBK7231T_App), or ESPHome through [LibreTiny](https://docs.libretiny.eu/) | [OpenBeken's device list](https://openbekeniot.github.io/webapp/devicesList.html), and which chip is inside |
| Tuya devices you would rather not open | [tuya-cloudcutter](https://github.com/tuya-cloudcutter/tuya-cloudcutter), over Wi-Fi | Only units whose stock firmware is still unpatched. Tuya's own app stops working for that device. The older [tuya-convert](https://github.com/ct-Open-Source/tuya-convert) last changed in 2024 |
| ESP-based LED strip controllers | [WLED](https://kno.wled.ge/) ([web installer](https://install.wled.me/)); see [WLED controllers](devices/wled-controller.md) | |
| Sengled Wi-Fi bulbs | [SengledTools](https://github.com/HamzaETTH/SengledTools) loads Tasmota, ESPHome or WLED over Wi-Fi; see [Sengled bulbs](devices/sengled-wifi-bulb.md) | Models with the WF863 module only (W31-N15, W31-N11, W21-U23). W12-N15, W21-N13 and W11-N13 cannot be flashed this way |
| Sengled Smart Hub G4 (E39-G8C) | Turns it into a local Zigbee coordinator. [rtl8196e-gateway](https://github.com/jnilo1/rtl8196e-gateway) for the 16 MB board with an EFR32 radio; [sengled-g4-em357-zigbee](https://github.com/ckmoore15/sengled-g4-em357-zigbee) for the 8 MB board with an EM357 radio | Open it and read the flash and radio chips: one name covers both boards, and each image is wrong for the other. Back up the flash over serial first. On the EM357 board the original radio firmware cannot be backed up, so there is no way back. The result accepts radio commands on TCP 8888 with no password; keep it on a trusted network |
| Xiaomi LYWSD03MMC and related thermometers | [ATC_MiThermometer](https://github.com/pvvx/ATC_MiThermometer) from [a browser](https://pvvx.github.io/ATC_MiThermometer/TelinkMiFlasher.html), or [ZigbeeTLc](https://github.com/pvvx/ZigbeeTLc) for Zigbee | The board mark. B1.5 and B1.6 boards take it but are [not recommended](keeping-devices-alive.md#3-replacement-firmware-hardware-replace-the-brain) |
| Tuya SGS01 soil sensor | [SGS01BTHome](https://github.com/haraldapp/SGS01BTHome); see [Tuya soil tester](devices/tuya-bt-soil-tester.md) | |
| CH582M Bluetooth LED name badges | [badgemagic-firmware](https://github.com/fossasia/badgemagic-firmware); see [LED name badge](devices/bluetooth-led-name-badge.md) | The chip. Look-alike badges use others |
| Zigbee USB sticks | [Z-Stack builds](https://github.com/Koenkk/Z-Stack-firmware) for TI sticks, [this web flasher](https://darkxst.github.io/silabs-firmware-builder/) for the Silicon Labs sticks it lists | [Zigbee2MQTT's adapter notes](https://www.zigbee2mqtt.io/guide/adapters/) |

### Heating, kitchen, garden and garage

| Device | Firmware | Check first |
|---|---|---|
| Nest Learning Thermostat, 1st and 2nd generation | [No Longer Evil](https://docs.nolongerevil.com/introduction); see [Nest gen 2](devices/nest-learning-thermostat-gen2-nolongerevil.md) | [Which generation you have](https://docs.nolongerevil.com/compatibility); the 3rd is not supported, and the 1st has to be opened. The project calls it experimental and says not to use it on heating you depend on |
| June Oven, 2nd generation | [Project July](https://project-july.org/setup/); see [June with Project July](devices/june-oven-project-july.md) | Make its backup first. The project lists the 1st generation as untested and the 3rd as blocked by the hardware |
| Eight Sleep pods | [free-sleep](https://github.com/throwaway31265/free-sleep) for Pod 3, 4 and 5; [opensleep](https://github.com/LiamSnow/opensleep) for Pod 3 | Pods 1 and 2 are not compatible with free-sleep |
| Robot vacuums | [Valetudo](https://valetudo.cloud/) removes the cloud from a rooted robot; it runs beside the vendor firmware | [The supported list](https://valetudo.cloud/pages/general/supported-robots/). If a robot is not on it, it is not supported |
| Security+ garage openers | [ratgdo](https://paulwieland.github.io/ratgdo/) add-on board, [firmware installer](https://ratgdo.github.io/esphome-ratgdo/); see [ratgdo](devices/ratgdo.md) | The colour of the opener's learn button |
| OpenEVSE chargers, OpenSprinkler controllers | The makers' own open firmware: [OpenEVSE](https://github.com/OpenEVSE/openevse_esp32_firmware), [OpenSprinkler](https://github.com/OpenSprinkler/OpenSprinkler-Firmware); see [OpenEVSE](devices/openevse.md) | |
| Nabaztag/tag | [ServerlessNabaztag](https://github.com/andreax79/ServerlessNabaztag); see [Nabaztag](devices/nabaztag-tag-serverless.md) | |

### Cameras

| Device | Firmware | Check first |
|---|---|---|
| Cameras with an Ingenic chip, many Wyze models included | [Thingino](https://thingino.com/) | [Its camera list](https://thingino.com/cameras) names chip, image sensor and Wi-Fi part. Match all three, because one camera name covers several boards |
| Cameras with other chips | [OpenIPC](https://openipc.org/) | [Its supported hardware](https://openipc.org/supported-hardware/featured) |
| Ingenic T20 and T31 cameras you want to keep on vendor firmware | [wz_mini_hacks](https://github.com/gtxaspec/wz_mini_hacks), from an SD card you can take out again | No longer in active development; its author recommends Thingino |

### E-bikes and scooters

| Device | Firmware | Check first |
|---|---|---|
| Bafang BBS02 and BBSHD | [bbs-fw](https://github.com/danielnilsson9/bbs-fw); see [Bafang BBS02](devices/bafang-bbs02.md) | |
| Tongsheng TSDZ2 | [TSDZ2-Smart-EBike-1](https://github.com/emmebrusa/TSDZ2-Smart-EBike-1), the branch still being worked on; see [TSDZ2](devices/tsdz2-tongsheng.md) | Your display model |
| Xiaomi and Ninebot scooters | [ScooterHacking wiki](https://wiki.scooterhacking.org/doku.php), which also keeps [original firmware](https://github.com/scooterhacking/firmware) for going back | Local speed and power limits. The wiki warns that some pages are years old |

### Watches, displays and players

| Device | Firmware | Check first |
|---|---|---|
| PineTime | [InfiniTime](https://github.com/InfiniTimeOrg/InfiniTime); see [PineTime](devices/pinetime-infinitime.md) | |
| Bangle.js | [Espruino](https://www.espruino.com/Bangle.js), the maker's own; see [Bangle.js](devices/banglejs-watches.md) | |
| Pebble | [PebbleOS](https://pebbleos.readthedocs.io/latest/) for building the firmware, [Rebble](https://rebble.io/) for the online services; see [Pebble](devices/pebble-smartwatch.md) | |
| Spotify Car Thing | [Nocturne](https://usenocturne.com/) or [bridgething](https://bridgething.com/); see [Car Thing](devices/spotify-car-thing-bridgething.md) | |
| Ulanzi TC001 and TC002 pixel clocks | [AWTRIX NG](https://blueforcer.github.io/awtrix-ng/) | AWTRIX 3, which older guides name, is discontinued |
| Tidbyt | [Tronbyt](https://tronbyt.com/) ([firmware](https://github.com/tronbyt/firmware-esp32)) | |
| Anki Vector, unlocked units | [WireOS](https://github.com/os-vector/wire-os); see [Vector](devices/vector-robot.md) | Production robots stay on stock firmware |
| iPods and other older music players | [Rockbox](https://www.rockbox.org/) | [Its device status list](https://www.rockbox.org/wiki/TargetStatus) |

### Routers and 3D printers

| Device | Firmware | Check first |
|---|---|---|
| Routers and access points | [OpenWrt](https://openwrt.org/toh/start), [DD-WRT](https://dd-wrt.com/support/router-database/), [FreshTomato](https://wiki.freshtomato.org/doku.php/hardware_compatibility) for Broadcom models, [Asuswrt-Merlin](https://www.asuswrt-merlin.net/) for ASUS | The hardware version on the label. One model number often covers several boards |
| 3D printers | [Klipper](https://www.klipper3d.org/) or [Marlin](https://marlinfw.org/) | The controller board, and your existing configuration and calibration values |

## What this page leaves out

- **Firmware that adds encryption.** The US amateur rules
  [ban messages encoded to hide their meaning](https://www.law.cornell.edu/cfr/text/47/97.113).
- **Leaked, cracked or decompiled firmware**, and repositories that carry it.
- **Re-uploads.** Download from the project itself, even when a mirror is
  quicker.
