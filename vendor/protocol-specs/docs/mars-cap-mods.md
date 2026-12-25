# MARS/CAP Mods and Transmit Unlocks

Amateur radios leave the factory with transmit locked to the ham bands of one
country. A MARS/CAP mod takes that lock off. On HF radios and older VHF radios
it is a small hardware change, usually one diode, one resistor or one solder
bridge. On many newer handhelds it is a key press, or a setting in the
programming software.

This page lists what has been published for each radio, who published it, and
how far to trust it. **Nobody on this project has tried any of it.** Links were
checked on 2026-12-23. For replacement firmware, see
[Custom Firmware You Can Load Yourself](custom-firmware.md).

## Read this first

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

"MARS/CAP" is only the name of the mod. MARS is the US military's volunteer
radio service, and CAP is the Civil Air Patrol. Owning a radio with the mod
makes you a member of neither.

## When you may transmit

This is a plain reading of public documents, not legal advice.

| You are | With an opened radio you may transmit |
|---|---|
| A licensed ham, on an ordinary day | In the ham bands your licence covers, exactly as before. Modifying your own ham radio is legal, but [using it outside the ham bands is not](https://www.arrl.org/60-meter-faq) |
| A MARS member | On the HF frequencies MARS assigns you. The US government's radio manual allows modified ham gear there ([section 12.11](https://redbook.ntia.gov/view/12-12)). How to join: [Army MARS](https://www.usarmymars.org/join-army-mars), [Air Force MARS](https://afmars.com/downloads/AFMARS%20General%20Information%2001%20Oct%202026.pdf) |
| A SHARES station | As your SHARES authorisation says, HF only. It is [not open to individual hams](https://www.cisa.gov/resources-tools/programs/shared-resources-shares-high-frequency-hf-radio-program/shares-faqs), though MARS members can qualify |
| A CAP member | On CAP's frequencies, but only with a radio that meets federal (NTIA) standards. [CAP's regulation](https://www.gocivilairpatrol.com/media/cms/R100_001_162D77B8183A1.pdf) makes no exception for modified ham gear, HF included |
| A GMRS, FRS, MURS or CB user | Not at all. Those services need a [certified radio](https://www.law.cornell.edu/cfr/text/47/95.335), and adding transmit frequencies to one [ends its certification](https://www.law.cornell.edu/cfr/text/47/95.337). A GMRS licence does not cover an opened ham radio |
| A business, marine or aviation user | Not at all, for the same reason: [business and public safety](https://www.law.cornell.edu/cfr/text/47/90.203), [marine](https://www.law.cornell.edu/cfr/text/47/80.203) and [aviation](https://www.law.cornell.edu/cfr/text/47/87.145) radios must be certified for their service |
| A Canadian ham | In the ham bands. With the Basic qualification you may reprogram a radio for those bands, and changing the hardware takes the Advanced one ([RIC-3](https://ised-isde.canada.ca/site/spectrum-management-telecommunications/en/licences-and-certificates/radiocom-information-circulars-ric/ric-3-information-amateur-radio-service), 4.5). [CFARS](https://cfars.net/join/) is the military affiliate route |
| Anyone, when a life is at stake and nothing else works | See [the emergency option](#the-emergency-option) |

## The emergency option

Picture a major earthquake in San Francisco. The phones are out, the power is
off, and someone near you is trapped or bleeding. An opened radio is a real
option then, and the US amateur rules say so:

> No provision of these rules prevents the use by an amateur station of any
> means of radiocommunication at its disposal to provide essential communication
> needs in connection with the immediate safety of human life and immediate
> protection of property when normal communication systems are not available.
>
> — [47 CFR 97.403](https://www.law.cornell.edu/cfr/text/47/97.403)

[Section 97.405](https://www.law.cornell.edu/cfr/text/47/97.405) says much the
same for a station that is itself in distress, and for any station helping it.
As far as the amateur rules go, "any means" is any band, any mode and any
power, past the usual [1,500 watt limit](https://www.law.cornell.edu/cfr/text/47/97.313)
if it comes to that. You do not need MARS or CAP for it.

### What it does not cover

- **It lifts the amateur rules, not every law.** We found no FCC decision
  either way on police, fire, aircraft or marine frequencies, and
  [hams disagree](https://www.k0nr.com/wordpress/2015/05/can-i-use-my-ham-radio-on-public-safety-frequencies-updated/)
  about them. In the [$34,000 case](https://docs.fcc.gov/public/attachments/FCC-24-134A1.pdf)
  the FCC rejected the argument that the ham had only meant to help. That order
  never mentions these two rules, so it does not settle the question.
- **It is written for amateur stations.** We found nothing that promises the
  same cover to someone with no licence. If a person will die and a radio is
  all you have, call for help anyway. A licence before that day is the better
  plan.
- **It is for the emergency itself.** The
  [ARRL's reading](https://www.arrl.org/files/file/Public%20Service/ARES/ARESmanual2015.pdf)
  (pages 15 and 16) is that the danger has to be happening or about to happen,
  and that normal systems have to be out of reach or not working. Its example:
  calling in a medical helicopter counts, and arranging the tow trucks
  afterwards does not.
- **Faking it is a crime** of its own ([47 U.S.C. 325](https://www.law.cornell.edu/uscode/text/47/325)).
- **Other countries have their own rules.** We found no matching exception in
  [Canada's amateur standard](https://ised-isde.canada.ca/site/spectrum-management-telecommunications/en/licences-and-certificates/regulations-reference-rbr/rbr-4-standards-operation-radio-stations-amateur-radio-service),
  and could not open the regulations behind it.

The FCC's [Wildfire Communications Advisory](https://www.fcc.gov/wildfire-communications-advisory)
is reported to point hams to 97.403. Its site refuses automated readers, so we
could not read it. Open it yourself before you lean on it.

### If it comes to that

1. **Try 911 first, by voice and by text.** California law has required every
   911 centre to [take texts since 2021](https://www.caloes.ca.gov/wp-content/uploads/PSC/Documents/NextGen9-1-1Annual2020TextTo9-1-1.pdf).
2. **Go where someone is listening.** Try your local repeaters and emergency
   nets, then the [national calling frequencies](https://www.arrl.org/band-plan),
   146.520 and 446.000 MHz. Near the water, marine
   [channel 16](https://www.navcen.uscg.gov/radio-watchkeeping-regulations)
   (156.800 MHz) is the distress channel, and boats with a marine radio must
   keep a watch on it. An opened handheld will not raise San Francisco's police
   or fire crews: they are on a
   [digital 800 MHz network](https://www.sf.gov/sites/default/files/2024-03/B%26P%20Presentation%2003.15.24.pdf)
   that a 2 m and 70 cm radio cannot reach.
3. **Listen before you talk.** If the channel is busy, wait for a gap, unless
   seconds matter.
4. **Say who you are, where you are, what is wrong and what you need.** Plain
   words, a few seconds, then listen.
5. **Use enough power to be heard.** Full power empties a battery you cannot
   recharge.
6. **Stop once help is on the way or a phone works.** Write down the times and
   frequencies you used, and lock the range again.

### Get ready now

Program your local repeaters and nets while the internet works. Save the
radio's factory settings before you change anything, and keep a charged spare
battery with it. If you want the wide range ready for the worst day, test it
once into a dummy load, then lock it and write the unlock steps on a card.

## Ask the maker or a dealer first

These routes are cleaner than a forum post, and some keep your warranty.

| Who | What they offer | Proof they ask for |
|---|---|---|
| Elecraft: [K3](https://ftp.elecraft.com/K3/Manuals%20Downloads/E740107%20K3%20Owner's%20man%20D10.pdf), [K3S](https://ftp.elecraft.com/K3S/Manuals%20Downloads/K3S%20Owner's%20man%20A1.pdf), [KX2](https://ftp.elecraft.com/KX2/Manuals%20Downloads/KX2%20owner's%20man%20B2.pdf), [K4](https://ftp.elecraft.com/K4/Manuals%20Downloads/K4BuiltInOperatingManualrevD14%28printable%29.pdf) | Wider transmit for MARS, on request (all four manuals say to ask) | The K4 manual says you must be authorised; the others do not say |
| FlexRadio 6400, 6600, 8400, 8600 | A US$399 [extended transmit module](https://www.flexradio.com/products/flex-8400-8600-extended-transmit-module/) plus a free unlock file made for your radio. The 6500 and 6700 [need only the file](https://community.flexradio.com/discussion/8029702/installing-the-ext-tx-in-a-6500). The Aurora [cannot be opened](https://community.flexradio.com/discussion/8031638/aurora-faq) | A current MARS, SHARES, CAP or Coast Guard Auxiliary credential, or CFARS in Canada |
| Ten-Tec | Details or an update for [eight models](https://www.tentec.com/ten-tec-transceivers-on-mars-bands/). The page is from 2016 | A copy of your MARS licence |
| GigaParts (US) | [Does the mod](https://www.gigaparts.com/mars-cap-modification) on many radios it sells, US$10 | None |
| Ham Radio Outlet (US) | Does the mod per model, US$34.95 to US$79.95 ([example](https://www.hamradio.com/detail.cfm?pid=71-002344)) | None stated. It says the mod is for people their organisation has authorised |
| ML&S (UK) | [Does the mod](https://www.hamradio.co.uk/mods-icom), £25, and says it voids the maker's warranty | Not stated |
| Pileup (EU) | [Opens new Xiegu G90s](https://xiegu.eu/product/frequency-extension/), €49.90 | Not stated |
| DX Engineering (US) | [Refuses](https://help.dxengineering.com/knowledgebase/article/DX-04385/en-us), and says no dealer may legally do it to a new radio | Does not apply |

Dealers disagree about warranty as well. GigaParts
[guarantees its own work](https://www.gigaparts.com/warranties-policy) for a
year on new radios, and says any other modification voids the warranty. We found
no public MARS page at Icom America or Yaesu USA, so ask them directly.

## Before you open a radio

1. **Check which country's version you have, not only the model.** The same
   diode number can do different jobs on the US, European and Japanese boards
   of one radio.
2. **Never carry a part number to another model.** Icom's IC-7410 and IC-9100
   both number these diodes from D1501 up. The IC-7410 sheet removes D1504 to
   D1507, and the IC-9100 sheet never touches them.
3. **Read the whole step.** Some of these changes *add* parts as well as
   removing them.
4. **The wrong part is not always undone by putting it back.** One IC-7300
   owner removed D413 by mistake, refitted it, and never got 6 m back.
5. **Write down menus, memories and alignment first.** Most of these end in a
   full reset. The FT-817, FT-818, FT-857 and FT-897 can also lose their
   [factory calibration](https://www.ka7oei.com/ft817_meow.html): 76 values,
   measured for your unit, that nobody else can give you.
6. **Yaesu radios look at these jumpers only during a reset.** Without one, a
   good mod looks like a failed one.
7. **Lift one end, or keep the part,** and take a photo before you start.
8. **Open is not the same as working.** The filters, final stage and antenna
   were designed for the ham bands. Outside them, power drops, stray signals
   rise and the final can fail. Check with a meter and a dummy load.

## How far to trust each row

The last column of every table says where the row comes from:

- **Maker**: the manufacturer's own sheet, often kept online by somebody else.
- **2+**: two or more people who do not seem to have copied each other.
- **1**: one person's report.
- **Disputed**: people disagree, or some say it did nothing.

Ranges are in MHz, as claimed by the source. None of them has been measured
here.

## Only need 60 m, 7.2 MHz or 146–148 MHz?

If you moved countries or gained a band, a smaller change may be all you need.
These open a little more and leave everything else locked.

!!! danger "Emergency or authorised MARS/CAP use only"
    Even these reach past what most licences allow: US hams have a few narrow
    slices of 60 m, and the change opens all 150 kHz of it. Read the
    [full warning](#read-this-first).

| Radio | Opens transmit by | Opens only | Where it comes from |
|---|---|---|---|
| IC-7300, Europe | removing D405 | 5.255–5.405 | **1**: [YO3HJV](https://yo3hjv.blogspot.com/2016/03/icom-ic-7300-marscap-extended-tx.html?m=1) |
| IC-7100, US | removing D6310 | 5.255–5.405 | **Maker**: [Icom America sheet](https://www.472khz.org/media/IC_7100mod.pdf) |
| IC-705, Europe | removing D935 | 5.255–5.405 | **1**: [Funkbasis thread](https://www.funkbasis.de/viewtopic.php?p=570410) (German) |
| IC-7610, Europe (version 13) | removing one diode, shown by position | 5.255–5.405 | **2+**: [PA2DB's PDF](https://www.f1nqp.fr/fichier/IC-7610/MODS/1517506878_5729_Icom-IC-7610-RX-and-TX-mods.pdf), [HB9AMO](http://www.hb9amo.net/60m-unlock.php) |
| IC-7850, IC-7851 | removing D3364 (60 m), D3363 (40 m), D3365 (475 kHz) or D3366 (137 kHz) | 5.255–5.405; 7.0–7.3; 0.472–0.479; 0.1357–0.1378 | **Maker**: [Icom sheet](http://www.pa3hgt.nl/IC-7851-Technical-information-TRX.PDF) |
| IC-9100 | removing D1515 (60 m) or D1517 (40 m) | 60 m; 7.0–7.3 | **2+**: [DJ7AQ](http://blog.pauls.li/?p=295), [sheet on WorldwideDX](https://www.worldwidedx.com/attachments/ic-99100-pdf.4412/) |
| IC-9700, Europe | removing D332 | 144–148, 430–450, 1240–1300 | **2+**: [XReflector](https://radio.xreflector.es/index.php/2024/02/12/icom-ic-9700-rx-tx-mars-mods/), [Hellas Zone](https://hellaszone.com/index.php/ham-news/544-ic-9700-mod-frequency-modification). Both say no wider change is known |

## Icom

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#read-this-first) before you key up.

**HF and all-mode radios**

| Radio | Opens transmit by | Range claimed | Watch out for | Where it comes from |
|---|---|---|---|---|
| IC-7300, US | removing D422 only | Not stated | Its neighbours do other jobs. You can lift one end so it goes back later | **2+**: [PRC-77](https://www.prc-77.com/2022/04/mars-mod.html), [WorldwideDX](https://www.worldwidedx.com/threads/ic-7300-confusion.265600/), [another thread](https://www.worldwidedx.com/threads/ic-7300-full-tx-unlock-mars-mod.259241/) |
| IC-7300, Europe | removing D422. D419 must stay | 0.1–74.8 | Removing D413 by mistake lost one owner 6 m for good | **2+**: [YO3HJV](https://yo3hjv.blogspot.com/2016/03/icom-ic-7300-marscap-extended-tx.html?m=1), and the US pages agree on D422 |
| IC-705, Europe and Canada | removing D921 and D935 | 1.6–54, 68–74.6, 118–174, 400–470 | Under a metal shield. The front panel, ribbons and small coax come off first | **2+**: [DJ7AQ](http://blog.pauls.li/?p=449), [VE2YMM](https://ve2ymm.com/archives/355) (French) |
| IC-705, US | removing one diode, shown by photo | Not stated | Only one, unlike Europe | **1**: [PRC-77](https://www.prc-77.com/2024/04/mars-modding-ic-705.html) |
| IC-705, Japan | nothing known | None | **Do not follow the other recipes.** D921 is the repeater shift here | **2+**: [Japanese blog](https://ameblo.jp/hdmbe117/entry-12653790269.html), [Funkbasis](https://www.funkbasis.de/viewtopic.php?t=58162) (German) |
| IC-7610 | removing two diodes, shown by position | 1.6–30, 50–54 | No part numbers are printed. Check them in the service manual | **1**: [PA2DB's PDF](https://www.f1nqp.fr/fichier/IC-7610/MODS/1517506878_5729_Icom-IC-7610-RX-and-TX-mods.pdf) |
| IC-7760, Europe | removing D7315 (control unit) **and** D4115 (RF deck) | 0.1–60 | Both units need it. The RF deck's panels are easy to damage. US radios: dealer only | **1**: [DJ7AQ](http://blog.pauls.li/?p=525) |
| IC-7100, US, narrowest of three | removing D6315 only | 1.6–26, 28–30, 50–54, 144–146, 430–440 | Pick one of the three. UK and Japanese boards [differ](https://wiki.oarc.uk/radios:ic-7100) | **Maker**: [Icom America sheet](https://www.472khz.org/media/IC_7100mod.pdf) |
| IC-7100, US, middle | removing D6316 only | 1.6–54, 68–74.8, 118–174, 400–470 | One owner [lost transmit](https://ic7100.blogspot.com/2015/06/icom-ic-7100-expanded-frequency-mod.html) doing this | **Maker**: the same sheet |
| IC-7100, US, widest | removing D6316 and D6315 | 0.1–200, 400–470 | | **Maker**: the same sheet |
| IC-7000, US | removing D2172 and D2170 | 1.6–54, 118–174, 400–470 | | **Maker**: [Icom America sheet](https://www.pc5e.nl/downloads/ic7000/Mods/Icom%20-%203668_IC-7000_MARS_CAP_TX_Mod.pdf) |
| IC-7410 | **adding** D1503, and removing D1504 to D1507 | 1.6–30, 50–54 | The sheet has two wider versions, with D1505 or D1506 fitted instead | **Maker**: [Icom sheet](https://www.worldwidedx.com/attachments/1307030055_4780_icom_ic-7410_tx_rx_mod-pdf.4781/) |
| IC-9100, HF and 6 m | **adding** D1503 and D1502, and removing D1508 | 1.6–30, 50–54 | The sheet has two wider versions. Reset with F-INP and M-CLR held at switch-on | **Maker**: [Icom sheet](https://www.worldwidedx.com/attachments/ic-9100_mars_cap_and_others-pdf.8042/), and [DJ7AQ](http://blog.pauls.li/?p=295) agrees |
| IC-9100, 2 m | **adding** D1503 and D1509, and removing D1510 | 136–174 | D1503 has to be fitted for any IC-9100 change | **Maker**: the same sheet |
| IC-9100, 70 cm | **adding** D1503, and removing D1511 | 420–480 | | **Maker**: the same sheet |
| IC-9100, 23 cm (optional unit) | **adding** D1503, and removing D1512 | 1240–1320 | | **Maker**: the same sheet |
| IC-7850, IC-7851 | removing D3367 and D3368 | 1.6–30, 50–54 | The sheet has two wider versions. The French radio is sold without D3367, so check it first | **Maker**: [Icom sheet](http://www.pa3hgt.nl/IC-7851-Technical-information-TRX.PDF) |
| IC-7700, Europe | lifting the last four diodes in the right-hand column | 1.6–30, 50–54 | Found by trial and error | **1**: [printout of a mods.dk article](https://www.ure.es/wp-content/uploads/wpforo/default_attachments/media/kunena/attachments/3208/ModificacionesTX_RSIcom7700.pdf) |
| IC-7600 | removing D56, D57, D58 and D59. D51 must stay | Not stated | The author had not done it | **1**: [W3DFX](https://www.w3dfx.com/ham-radio/mods-hacks-and-guides/icom/ic-7600) |
| IC-718 | removing D54 (early radios, 6-pin power socket), or D53, D54 and D55 (later, 4-pin) | 1.6–30 | Look at the power socket first | **2+**: [HFLink](https://hflink.com/icom/ic718/ic-718_mars-cap-60m_mod.pdf), [WorldwideDX](https://www.worldwidedx.com/threads/2024-ic-718-broadband-transmit-modification-wanted.269431/) |
| IC-7200 | removing D49 | Not stated | Some radios have no D49, and one of those was already open. Another thread says "R-49" | **Disputed**: [one](https://www.worldwidedx.com/threads/ic-7200-mars-mod-needed.154743/), [two](https://www.worldwidedx.com/threads/icon-ic-7200-mod.168782/) |
| IC-703 | removing D5807 and D5806 | 0.1–60 | | **Maker**: [Icom America sheet](https://www.qsl.net/sp9hzx/img/ic703plus_mars.pdf) |
| IC-706MKIIG, US | removing D2030 | HF, VHF and UHF | Full reset, memories lost | **2+**: [KV5R](https://kv5r.com/ham-radio/icom-706mkiig/706-frequency-expansion/), [Flash Offroad](https://flashoffroad.com/radio/icom_install/MARSmod.htm), [Baltic Lab](https://baltic-lab.com/2013/09/ic-706-mkii-extended-tx-modification/) |
| IC-706MKIIG, Europe | removing positions 5, 6 and 9 of 11. Position 10 stays | 0.5–175, 400–470 | The US recipe removes position 10 instead | **1**: [Z33T](https://www.qsl.net/z33t/ic-706mkiig_tx_mod_eng.html) |
| IC-706MKII (not the G) | removing two diodes, described by position | Not stated | Memories lost | **1**: [KF4TUZ](https://qsl.net/kf4tuz/mkii.html) |
| IC-756PRO II | removing three diodes, shown by photo | 0.5–60 | Do not use the PRO III numbers | **1**: [Z33T](https://www.qsl.net/z33t/ic-756pro2_tx_mod_eng.html) |
| IC-756PRO III | removing D3751, D3752 and D3753 | 1.6–30, 50–54 | | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/ic-756-pro3-expand-freq-mod.119144/), quoting mods.dk |

**VHF and UHF radios**

| Radio | Opens transmit by | Range claimed | Watch out for | Where it comes from |
|---|---|---|---|---|
| ID-51A | removing D11 (VHF) and D10 (UHF) | 137–174, 400–479 | | **Maker**: [Icom America sheet](https://www.worldwidedx.com/attachments/id-51-mars-cap-mod-pdf.9577/) |
| ID-31A | removing D11 | 400–479 | | **Maker**: [Icom America sheet](https://www.worldwidedx.com/attachments/id-31a-pdf.6444/) |
| IC-2300H | removing D13 | 136–174 | | **Maker**: [Icom America sheet](https://www.worldwidedx.com/attachments/ic-2300mod-pdf.8302/) |
| ID-5100A, ID-5100E | removing D312 and D310 | 137–174, 400–470 | Two neighbours change the radio's country version | **2+**: [WorldwideDX](https://www.worldwidedx.com/threads/icom-id-5100-expanded-tx-rx-mod.169126/), [DJ7AQ](http://blog.pauls.li/?p=353) |
| ID-52E | removing two diodes, shown by photo | Not stated | Take the SD card out first. A lifted track can ruin the radio | **2+**: [DJ7AQ](http://blog.pauls.li/?p=468), [GD5MUP](https://radio.muppix.net/2025/08/wide-banding-mars-mod-for-id-52/) |
| ID-5200A | removing the top two diodes of the right-hand column | 137–174, 400–470 | No numbers are visible | **1**: [WorldwideDX library](https://www.worldwidedx.com/dx-radio-library/document?id=15498) |
| IC-2730A | removing D307 and D315 | Not stated | The IC-2730D [does not have them](https://www.worldwidedx.com/threads/icom-2730d-tx-expansion-mod-help.220357/) | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/icom-ic-2730-mars-mod.182672/) |
| IC-2820H, US | removing jumpers 5 and 6. Jumper 7 stays | 137–174, 400–470 | The photo may show a European board | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/icom-ic-2820h-extended-transmit-modification-for-usa-models.58693/) |
| IC-V80 | removing one diode by the power switch | 136–174 | No number is printed | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/icom-v80-mars-cap-mod.58479/) |
| IC-T10 | moving one tiny 47K resistor to the next pad | Same as receive | Very small, and easy to lose | **1**: [The Order Wire](https://theorderwire.com/2023/07/23/ugly-but-it-works-mars-cap-mod-for-the-icom-ic-t10-ht/) |

## Yaesu

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#read-this-first) before you key up.

**HF and all-mode radios**

| Radio | Opens transmit by | Range claimed | Watch out for | Where it comes from |
|---|---|---|---|---|
| FTX-1 | bridging J1 on the main board, then a reset | 1.8–54, with VHF and UHF unchanged | One owner saw no effect on two radios | **Disputed**: [Ham Radio Shop](https://hamradioshop.it/en/blogs/news/ftx1-modifica-di-espansione-di-banda), [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-ftx-1-mars-modification.270157/) |
| FTDX10 | bridging JP1006, then a reset | Not stated | | **2+**: two owners in [one thread](https://www.worldwidedx.com/threads/ft-dx10-full-wide-band-mod-or-mars-mod.265433/) |
| FT-991 | bridging JP3003, then a hard reset (hold FAST and LOCK at switch-on) | 1.8–30, 50–54, with VHF and UHF unchanged | Every menu setting is lost. One owner saw no change | **2+**: [one](https://www.worldwidedx.com/threads/ft991-mod-where-is-the-cntl-unit.180173/), [two](https://www.worldwidedx.com/threads/ft-991-mars-mod.221024/). Yaesu has its own sheet for MARS and CAP members, so ask for it |
| FT-991A | bridging the same position as the FT-991 | HF only | The first try often looks like a failure | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/ft-991-mars-mod.221024/) |
| FT-891 | bridging two pads, shown by photo | Not stated | A radio built in 2019 had different pads | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/ft-891-anyone-try-this-mod.229903/) |
| FT-857, FT-897 (all versions) | leaving JP1006, JP1007, JP1008 and JP1009 closed, then a full reset | 1.8–56, 137–164, 420–470 | Write down the alignment values first. Repeater shift and the 60 m presets go. Sources differ on JP1001 and JP1002 | **2+**: [DG2IAQ's collection](https://www.rigpix.com/yaesu/ft857-897_modcollection.pdf), [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-ft-857d-ft-897d-857-897-frequency-modification-expansion.28511/), [W5AKY](https://qsl.net/sp9hzx/img/FT897D_MARS.pdf) |
| FT-817, FT-818 | changing solder jumpers, with no agreed pattern | Not stated | The factory calibration can be lost | **Disputed**: [KA7OEI](https://www.ka7oei.com/ft817_meow.html) explains why that page prints no pattern |
| FT-450D | clearing the top jumper of JP2002 to JP2009 and bridging the sixth | Not stated | One owner skipped the bridge and it still worked. The thread has the reset keys | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-ft-450d-extended-tx-mod.151072/) |
| FTDX3000 | bridging pad 5 of 9, then a full reset | 1.8–30, 50–54 | All settings are lost | **1**: [Alex Smirnov](https://www.alexsmirnov.us/2023/10/22/modification-for-ft-dx3000-to-transmit-on-all-available-frequencies/) |
| FT-950 | bridging pad 5 of JP3001 to JP3009, then a full reset | 1.8–30, 50–54 | All settings are lost | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-ft-950-extended-tx-mod.66475/) |
| FT-2000 | bridging pad 04 of the JP30xx group, then a reset | 1.8–30, 50–54 | | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-ft-2000-11-meter-modification.48947/), a mods.dk copy |
| FTDX1200 | bridging jumper 5 | Not stated | Second-hand, from a video | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-ftdx-1200-mars-mod.165305/) |

**VHF and UHF radios**

| Radio | Opens transmit by | Range claimed | Watch out for | Where it comes from |
|---|---|---|---|---|
| FT-65R, FT-4XR | holding PTT and T/Call at switch-on, then typing 32406665 or 62406665 | 137–174, 420–470 | US radios are reported to refuse it. Nobody has settled which code fits which version | **Disputed**: [Friendly Skies](https://www.friendlyskies.net/fmk/index.php?tpl=Radio-Yaesu-Settings.html) |
| FT-60R | removing one resistor, shown by photo | Not stated | Memories lost | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-ft-60r.150755/) |
| FT-3DR | removing the "000" resistor behind the plug on the back | Not stated | Full reset | **1**: [Ham Shack Reviews](https://hamshackreviews.com/yaesu-ft3dr-mars-modification/) |
| FT-5DR | removing the one resistor behind the rubber plug | Not stated | The page shows no photo of it | **1**: [Ham Shack Reviews](https://hamshackreviews.com/yaesu-ft5dr-mars-modification/) |
| VX-6R, US | opening jumper 4 of 8, counted from the left | 137–174, 222–230, 420–469 | Memories lost | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-vx-6r-tx-mod.58680/) |
| VX-6E, Europe | holding BAND, HM/RV and D at switch-on, after a full reset | Not agreed | Later owners say it does nothing | **Disputed**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-vx-6e-soft-mod.97130/) |
| VX-7R | opening jumper 5. Leave jumper 4 alone | 50–54, 140–174, 222–225, 420–470 | Jumper 4 opens most of 40–580, aircraft and police bands included | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-vx-7r-mars-mod.62066/) |
| VX-8R, VX-8DR | removing the resistor beside the Bluetooth plug | 50–54, 140–174, 222–225, 420–470 | Settings lost, and the waterproof seal needs replacing | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-vx-8r-mod-first-on-the-internet.31824/) |
| VX-8E, VX-8DE | a key sequence, in the thread | Not stated | European version only | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/yaesu-vx-8-vx-8dr-mars-cap-freeband-mods.68310/) |
| VX-8GR | removing the right-hand resistor | Not stated | Leave switch S1005 alone | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/vx-8gr-out-of-band-mod-and-mystery-switch.85804/) |
| FTM-400DR, FTM-400XDR, US | removing R1848 | 137–174, 420–470 | **Europe has the two positions the other way round, and removing the wrong one stops the radio starting.** One well-known PDF says R1548, which is not in [Yaesu's parts list](https://www.repeater-builder.com/yvs/pdfs/yaesu-ftm-400dr-de-xdr-xde-technical-supplement.pdf) | **2+**: [one](https://www.worldwidedx.com/threads/ftm-400dr-mars-mod.164673/), [two](https://www.worldwidedx.com/threads/mars-mod-ftm400d.164277/) |
| FTM-100DR, US | removing one resistor, shown by photo | 138–174, 400–512 | Several owners got a "REGION ERROR" and had to refit it. The common recipe that says R1850 is for Europe | **Disputed**: [G7LTT](https://g7ltt.blogspot.com/2016/05/yaesu-ftm-100dr-wideband-tx-modification.html), read the comments |
| FT-8800R, FT-7900R, US | removing the front resistor beside the processor | 137–174, 420–470 | An Australian radio stopped transmitting | **2+**: [Baltic Lab](https://baltic-lab.com/2014/05/yaesu-ft-8800-extended-tx-marscaps-mod/), [WorldwideDX](https://www.worldwidedx.com/threads/ft-8800-extended-tx-and-rx-mod.107850/) |
| FT-7800E, FT-7900E, Europe | moving the jumper from R1289 to R1290 | 136–174, 420–470 | Memories lost | **1**: [CQ.SK](https://cq.sk/en/yaesu-ft-7800-7900e-tx-rozsirenie) |

## Kenwood

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#read-this-first) before you key up.

| Radio | Opens transmit by | Range claimed | Watch out for | Where it comes from |
|---|---|---|---|---|
| TS-890S | removing R55 on the control unit, then a full reset | 1.705–30, 49–54, and 0.1–0.522 at the drive output only | | **Maker**: [Kenwood USA bulletin ASI-0109](https://ure.es/wp-content/uploads/wpforo/attachments/848/37-APERTURA-BANDAS.pdf) |
| TM-281A, US | removing R768 | 136–174 | Mind the display ribbon cable | **Maker**: [Kenwood USA bulletin ASI-0104](https://manuals.repeater-builder.com/Kenwood/tm/TM-281A-MARS-CAP-Mod.pdf) |
| TS-990S | removing R335 | 1.705–30, 49–54 | | **1**: [PA2DB](https://pf9z.com/download/TS990/ts_990_mods.pdf), a mods.dk copy |
| TS-590S | removing R900, then a reset | Not stated | Said to be the same on the TS-590SG. Check the board first | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/kenwood-ts-590s-extended-tx-mod.80468/) |
| TS-480HX, TS-480SAT | removing R221 | Not stated | European radios need more for full 40 m | **1**: [Funkwelt](https://www.funkwelt.net/afu-amateurfunk/kenwood-ts-480hx-mars-mod/) |
| TS-2000 | removing R53, then a full reset | 1.705–30, 49–54, 142–152, 420–450 | Memories lost | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/kenwood-ts-2000-mars-cap-mod.59020/) |
| TS-570D | removing R41 | Not stated | The sheet does not cover the TS-570S | **1**: [G6UNC](https://www.qsl.net/g6unc/ts570d.txt) |
| TS-450S, TS-690S | cutting D27. D23 stays | Not stated | | **1**: [BG4AGR](https://www.qsl.net/bg4agr/data/mods/kenwood/ts450.htm) |
| TH-D74A, TH-D74E | removing R761, then a reset | 136–174, 410–470, and 216–235 on the A | One owner measured under 3 W on 2 m afterwards | **2+**: [WorldwideDX](https://www.worldwidedx.com/threads/kenwood-th-d74-th-d75-extended-transmit-mod.221843/), [SV1JRF](https://sv1jrf.blogspot.com/2016/11/kenwood-th-d74-extended-tx-mod-mars.html) |
| TH-D75A | removing R2 | 142–144, 148–149, 216–222, 420–430 (one owner's list) | **Not on the TH-D75E**: it turns into the Japanese version | **1**: [the same thread](https://www.worldwidedx.com/threads/kenwood-th-d74-th-d75-extended-transmit-mod.221843/) |
| TH-D72A | removing D730 and D729, then a full reset | 136–174, 410–470 | The third diode stays | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/kenwood-th-d72-extended-tx-mod.85009/) |
| TH-F6A, US | removing one diode and one resistor, shown by picture | 137–174, 216–235, 410–470 | The wrong diode turns it into the European model | **1**: [YO3BN](https://www.yo3bn.ro/articles/kenwood_th-f7e/doc/th-f6a_th-f7a_all_mods.pdf) |
| TM-V71A, narrower | cutting wire W601, then a reset | 142–152, 420–450 | | **2+**: [WorldwideDX](https://www.worldwidedx.com/threads/kenwood-tm-v71a-mars-mod-mode-1.134500/), [Survival Monkey](https://www.survivalmonkey.com/threads/kenwood-ts-480-and-tm-d710g-mars-mods-and-upgrades.61399/) |
| TM-V71A, wider | cutting wire W601 and removing resistor "1", then a reset | 136–174, 400–470 | | **2+**: the same two pages |
| TM-D710A | removing W601, and J1 on US radios | Not stated | Memories lost. W601 is a wire on some radios and a resistor on others | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/kenwood-tm-d710-expanded-tx-rx-mod.162324/) |
| TM-D710GE, Europe | removing W601 | 136–174, 400–470 | Settings go back to default | **1**: [PC1MH](https://pc1mh-weblog.blogspot.com/2016/10/how-to-expand-transmit-frequencies-on.html) |
| TM-D710G, US | removing the green wire and one tiny resistor | Not stated | Shown by photo only | **1**: [Survival Monkey](https://www.survivalmonkey.com/threads/kenwood-ts-480-and-tm-d710g-mars-mods-and-upgrades.61399/) |

Both Kenwood bulletins carry the same line: "It is illegal to operate outside
the limits of your class license or permits."

## Alinco and Xiegu

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#read-this-first) before you key up.

| Radio | Opens transmit by | Range claimed | Watch out for | Where it comes from |
|---|---|---|---|---|
| Alinco DX-SR8T, DX-SR8E | bridging pad B, then a reset | 1.6–30 | Pad A is receive | **2+**: [unsigned sheet, probably Alinco's](https://qsl.net/oz1dgq/home-filer/alinco/dx-sr8te%20modification%20sheet.pdf), [777 Hacks](http://777hacks.blogspot.com/2017/11/alinco-dx-sr8t-expanding-transmit.html) |
| Alinco DR-235T | cutting the blue wire loop in the front unit | 200–300, only where it stays locked | Needs realignment far from 222–225 | **1**: [RigPix](https://www.rigpix.com/alinco/dr235_rxtx_expansion.txt) |
| Alinco DR-600 | cutting the blue wire in the head | 130–174, 400–517 | | **1**: [WorldwideDX](https://www.worldwidedx.com/threads/alinco-dr-600-extended-tx-mod.73641/) |
| Xiegu G90 | lifting one diode, marked by a white triangle | 0.5–30 | Voids the warranty. The filters are not built for the gaps between bands | **2+**: [W3DFX](https://www.w3dfx.com/ham-radio/mods-hacks-and-guides/xiegu/g90), [Hagensieker](https://hagensieker.com/2026/11/04/xiegu-g90-your-ultimate-portable-radio-solution/) |
| Xiegu X6100 | setting `fullband-tx=enable` in `/etc/xgradio/xgradio.conf` | 0.5–55 | A red F-TX box shows while it is on. Set it back to `disable` to lock | **2+**: [PA1PXL](http://pa1pxl.blogspot.com/2022/04/xiegu-x6100-extended.html?m=1), [K8JK](https://k8jk.wordpress.com/2023/03/31/is-your-next-rig-the-xiegu-x6100/) |
| Xiegu X6200 | the same setting | Not stated | Documented for firmware 1.0.1 to 1.0.6 only | **1**: [X6200 research notes](https://github.com/tom-acco/Xiegu-X6200-Research/blob/main/Full%20TX/README.md) |
| Xiegu X5105 | turning on menu 13, "Outband TX" | Not stated | In the 2017 manual, gone from the 2019 one | **Maker**: [2017 manual](https://pileupdx.com/wp-content/uploads/2018/01/X5105-Instruction-Manual-%EF%BC%881.0.03-050%EF%BC%89.pdf) |

Alinco's [parts table](https://www.rigpix.com/alinco/dr135_235_435_service.pdf)
suggests the DR-135T and DR-435T use the same kind of wire (JP3), but we found
no instructions for them. On the DJ-V57T, removing the blue wire
[did nothing](https://www.worldwidedx.com/threads/alinco-dj-v57t-dual-band.151603/).

## Baofeng, AnyTone, TYT and other software unlocks

No soldering here, so these are the easiest to do without thinking it through.
Save the radio's original image first. For some of them it is the only way
back.

!!! danger "Emergency or authorised MARS/CAP use only"
    Opening transmit does not license you to use it. Read the
    [full warning](#read-this-first) before you key up.

| Radio | Opens transmit by | Range claimed | Watch out for | Where it comes from |
|---|---|---|---|---|
| Baofeng UV-5R, UV-82, BF-F8HP | CHIRP: Settings › Other Settings, the VHF and UHF "Lower Limit", "Upper Limit" and "TX Enabled" boxes | What you type. A bench test found it transmits only on 128–176 and 384–524 | Never set the UHF lower limit to 2xx: CHIRP then [treats it as another radio](https://chirpmyradio.com/issues/9776). One owner's 100–200 and 300–500 [left transmit stuck on](https://chirpmyradio.com/issues/5953) | **2+**: [CHIRP](https://github.com/kk7ds/chirp/blob/master/chirp/drivers/uv5r.py), [Miklor](https://www.miklor.com/UV5R/UV5R-Expand.php). [How the setting is stored](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/targets/baofeng-uv5r-family.md) |
| Baofeng UV-5R sold for the ham bands only | holding PTT, Monitor and VFO at switch-on, until the screen says FACTORY | 136–174, 400–480 | Many US units ignore it | **Disputed**: [73 Electronics](https://www.73electronics.com/wp-content/uploads/2023/10/unlocking.pdf), [Modern Exodus](https://modernexodus.substack.com/p/unlocking-the-baofeng-uv-5r-to-access), [no effect here](https://www.paraglidingforum.com/viewtopic.php?t=108454) |
| Baofeng UV-17 Pro GPS | holding PTT, Menu and SK2 at switch-on | 136–174, 200–260, 400–520 | This model only. PTT and 5 at switch-on goes back to the ham bands | **1**: [Miklor](https://miklor.com/UV17pro/BandSet.php), marked for use outside the US |
| BTECH BF-F8HP Pro | holding PTT, SK2 and 1 at switch-on | 136–174, 200–260, 400–520 | This model only. PTT and 5 at switch-on goes back | **1**: [Miklor](https://miklor.com/F8HPPRO/BandSet.php), marked for use outside the US |
| Baofeng K6 (not the Quansheng UV-K6) | CHIRP: "Factory Modes", "220M TX" and "520M TX" | Not stated | Pick the original mode to go back | **1**: [CHIRP](https://github.com/kk7ds/chirp/blob/master/chirp/drivers/baofeng_uv17Pro.py) |
| Baofeng UV-5RM, UV-5RH | community tools that rewrite one value in its memory | Not stated | No way back is documented, and one of the tools has no clear author | **1**: [thread](https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE/issues/8) |
| AnyTone AT-D868UV, AT-D878UV, AT-D878UVII; BTECH DMR-6X2 | the "AT Options" program, which also turns on a test mode (PTT and 1 at switch-on) | Set by a mode number | **Changing the mode wipes the codeplug.** The numbers mean different things on the 868 and the 878 | **1**: [VK7ZJA's guide](http://www.radiomanual.eu/schemi/Vari/Alinco_DJ-MD5_AnyTone_AT-868UV_AT-D878UV_AT-D878UV-2_Btech_DMR-6X2_mods_and_information_VK7ZJA_2022.pdf) |
| AnyTone AT-779UV, Retevis RA25, Radioddity DB20-G | holding V/M at switch-on, then choosing a mode | 136–174, 400–490 in the widest mode | Memories are reset. The DB20-G is a GMRS radio, and opening it ends its certification | **2+**: [CHIRP](https://github.com/kk7ds/chirp/blob/master/chirp/drivers/retevis_ra25.py), [myGMRS](https://forums.mygmrs.com/topic/4009-radiodditty-db20-g-programming-issue/) |
| TYT MD-380, MD-390, MD-UV380 | holding both side buttons at switch-on | Not stated | Needs firmware 14.07 or later (18.03 on the MD-UV380). The radio gives no confirmation | **1**: [Buy Two Way Radios](https://www.buytwowayradios.com/blog/2019/03/how-to-unlock-tyt-dmr-radios.html), a dealer. The MD-2017 and MD-9600 are there too |
| TYT TH-9800 made before 2021 | TYT's software: Edit › Frequency Range, with the password on the dealer's page | 26–33, 47–54, 136–174, 400–480 | Save the first read. The dealer says it may be the only way back | **1**: [Radioddity](https://www.radioddity.com/blogs/all/th-9800-unlock), a dealer |
| TIDRADIO TD-H3 | holding PTT and `*` at switch-on, then choosing Normal | 136–600 is what CHIRP lists | The radio then reports itself as a different model, so choose that one in CHIRP | **1**: [M7SPI](https://www.m7spi.co.uk/tidradio-td-h3-frequency-unlock-step-by-step-guide/) |
| Radioddity GD-77, firmware 3.2.1 | holding SK1 and 7 at switch-on, then Menu | Not stated | Radioddity locked this version "to meet FCC rules" | **Maker**: [Radioddity](https://www.radioddity.com/blogs/all/gd-77-update-firmware-v3-2-1-software-v3-1-1) |
| Quansheng UV-K5, UV-K6, factory firmware | CHIRP: Unlock Settings, "F-LOCK" off, plus "200TX", "350TX" and "500TX" | 136–174, 400–470, and up to 600 with the extra switches | Custom firmware is on [its own page](custom-firmware.md#quansheng-uv-k5-uv-k6-uv-5r-plus-and-uv-k1) | **1**: [CHIRP](https://github.com/kk7ds/chirp/blob/master/chirp/drivers/uvk5.py) |
| Wouxun KG-Q10H | a CHIRP test driver: Settings › OEM Info, untick "Tx Range locked to Factory Setting" | 50–54, 136–175, 220–225, 400–480 | Not in the normal CHIRP. Its author says to save the first download | **1**: [CHIRP tracker](https://chirpmyradio.com/issues/10692). [A reviewer](https://hagensieker.com/2024/03/07/wouxun-kg-q10h-review/) confirms only that an unlock exists |
| Wouxun KG-UV8D, KG-UV8E, KG-UV9D Plus, KG-UV980P | CHIRP: the transmit limit boxes | What you type | CHIRP warns of hardware damage on the KG-UV980P | **1**: CHIRP [8D](https://github.com/kk7ds/chirp/blob/master/chirp/drivers/kguv8dplus.py), [8E](https://github.com/kk7ds/chirp/blob/master/chirp/drivers/kguv8e.py), [9D](https://github.com/kk7ds/chirp/blob/master/chirp/drivers/kguv9dplus.py), [980P](https://github.com/kk7ds/chirp/blob/master/chirp/drivers/kguv980p.py) |
| QYT KT-7900D | holding the Confirm key during the welcome screen, then a password | What you type | The manual does not print the password | **Maker**: [manual](https://www.qytradio.com/uploadfile/downloads/7900D%E8%8B%B1%E6%96%87%E5%85%AC%E7%89%88%E8%AF%B4%E6%98%8E%E4%B9%A6.pdf) |
| QYT KT-8900 | holding F at switch-on, then a password and six digits per band | What you type | | **1**: [CHIRP tracker](https://chirpmyradio.com/issues/5731) |

A range that CHIRP accepts is not a range the radio can transmit on. It only
shows what the box will take. Some radios need no unlock because they are sold
open, such as the [Radtel RT-950 Pro](https://www.radtels.com/products/radtel-rt-950-pro-27mhz-tx-rx-10w-walkie-talkie-am-fm-usb-lsb-cw-receive-gps-aprs-wireless-bluetooth-phone-programming-noaa-two-way-radio).
The warning covers those too.

## Radios with nothing we could use

We searched and found no published steps we could open and read. That is not
proof that none exist.

- **Icom:** IC-7300MK2, IC-7800, IC-905, IC-746PRO, ID-50A, ID-52A and ID-52A
  Plus, ID-4100A, ID-880H, IC-V86
- **Yaesu:** FT-710, FTDX101, FTDX5000, FT-70DR, FT-2980R, FT-8900R, FTM-200DR,
  FTM-300DR, FTM-500DR, FTM-510DR, FTM-6000R
- **Kenwood, Elecraft, Xiegu:** TM-D750A, KX1, G106
- **Handhelds and mobiles, factory firmware:** Baofeng UV-32, UV-21 Pro, UV-25,
  UV-5R Mini and DM-32UV; BTECH UV-PRO and GMRS-PRO; Vero VR-N76 and VR-N7500;
  Radioddity GA-510, GA-5WB, GM-30, DB25-G and DB40; Retevis RB series; Ailunce
  HA1; AnyTone AT-5888UV; TYT TH-8600; Leixen VV-898; Radtel RT-890 and RT-4D;
  Wouxun KG-1000G, KG-Q10G and KG-935G

Dealers sell the service for some of these, among them the
[FT-710](https://www.gigaparts.com/yaesu-ft-710-mars-cap-modification.html),
[FTM-500DR](https://www.hamradio.com/detail.cfm?pid=71-002352),
[ID-52A](https://www.hamradio.com/detail.cfm?pid=71-002343) and US
[IC-7760](https://www.gigaparts.com/icom-ic-7760-mars-cap-modification.html).

## Where to look up another radio

- [WorldwideDX modifications forum](https://www.worldwidedx.com/forums/amateur-radio-modifications.133/):
  the best open collection we found, with several makers' sheets attached
- [DJ7AQ's blog](http://blog.pauls.li/): original work on Icom radios, with
  photos
- [Repeater-Builder, Yaesu section](https://www.repeater-builder.com/yvs/y-v-s-index.html):
  Yaesu's own technical supplements, the best place to check a part number
- [RigPix](https://www.rigpix.com/): service manuals and a few mod notes
- [F1NQP](https://www.f1nqp.fr/): Icom documents, in French
- [mods.dk](https://www.mods.dk/): a very large collection that others copy from,
  but reading an article takes a free account, so we could not check it

Old forum posts still point at sites that have changed hands. hampedia.net now
redirects to a gambling page, and radioaficion.com's mod pages have been
replaced with spam, so stay off both. kb2ljj.com, g3nrw.net and m0nka.co.uk are
parked.

## What this page leaves out

- **Export radios sold for CB.** A "10 metre" radio that also covers CB is a
  different problem. The FCC says such a radio
  [cannot be certified](https://docs.fcc.gov/public/attachments/DA-11-984A1.pdf),
  and [the current rule](https://www.law.cornell.edu/cfr/text/47/95.987) agrees.
- **Cellular receive, encryption and trunked systems.**
- **Anything that breaks a password or licence check in the maker's software.**
  That is the only published route for the TYT TH-UV88 and Retevis RT85.

If you have done one of these on your own radio, please
[tell us](contributing/index.md) what you saw: the country version, the part,
the range it opened, and what stopped working.
