# Jawbone Jambox / Big Jambox / Mini Jambox

> **Status**: Identify-only (untested)
> **Protocol**: Bluetooth Classic (A2DP / AVRCP / HFP audio, SPP control channel); firmware over USB
> **Manufacturer**: Jawbone (AliphCom)
> **Manufacturer Status**: Shutdown (liquidated July 2017)

## Overview

The Jambox family are Bluetooth speakers sold from 2010 to 2016: the original
**Jambox**, the larger **Big Jambox** and the **Mini Jambox**. Jawbone went
into liquidation in 2017. Its website, the MyTALK update service and the
companion app's account backend are all gone.

The speakers themselves still work. Audio uses the standard A2DP, AVRCP and HFP
profiles, so any phone or computer can pair and play with no app. What went
away is the personalisation layer: voice packs, firmware updates and the app's
settings screens. This page records two local paths that survive:

1. **A vendor control channel over SPP.** The Android companion app
   (`com.jawbone.companion`) talks to the speaker over the standard Serial Port
   Profile using a small binary protocol. This project's static read of the app
   recovered the request and reply headers, the command and result tables, and
   the payloads of the version and battery reads. Most other payloads are
   unmapped.
2. **Firmware and voice packs over USB.** The community archived Jawbone's
   desktop updater and the last image for every model and voice, and the
   updater flashes them from a local file with no cloud.

The machine-readable spec is `device-specs/devices/jawbone-jambox.yaml`. It is
**identify-only**: a client can find the speaker and open the control socket,
but the spec declares no commands, because none has been tried on a real
speaker. Nothing here has been run against hardware.

## Hardware

| Property | Value |
|----------|-------|
| Models | Jambox (2010), Big Jambox (2012), Mini Jambox (2013) |
| Chipset | CSR BlueCore reported (unconfirmed) |
| Radio | Bluetooth Classic; Mini Jambox is Bluetooth 4.0 (A2DP 1.2, HFP 1.6) |
| FCC ID | Jambox V3J-JBE; Big Jambox V3J-J2011; V3J-J2013 is taken to be the Mini Jambox |
| Default Bluetooth name | `JAMBOX by Jawbone`; `BIG JAMBOX by Jawbone`; Mini not recorded |
| Category | `speaker` |
| Companion app | Jawbone (`com.jawbone.companion`, v2.5.13 read); its account sign-in is dead |
| Manual | [Jambox user guide (manuals.plus copy)](https://manuals.plus/m/6e85ca3267f396f8d6f00e007fe4588fb22f3cc0eaa5239de3a81403d3405464), original Jambox only, browser-blocked (403) to scripts |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: ordinary OS Bluetooth pairing |
| Method | `bt_classic_pairing` |
| PIN | `0000` if a host falls back to legacy PIN pairing (vendor guides, original and Big Jambox) |
| Passphrase protection | `not_applicable` |
| Confidence | Low: from vendor guides and the app, not run here |

Pairing mode, as the vendor guides describe it (the original and Big Jambox
also enter it by themselves the first time they are switched on):

- **Jambox:** slide the side power switch past ON to its top position and
  hold it for about three seconds. When the light flashes red and white,
  release the switch to the middle position. Pairing mode lasts three minutes.
- **Big Jambox:** hold the pairing button until the light flashes red and
  white. If that button has failed, owners report a workaround: press the J button (leftmost on top)
  seven to ten times quickly and hold it on the last press until the power
  light blinks red and orange
  ([iFixit](https://www.ifixit.com/Answers/View/538264/Alternative+pairing+mode+for+big+jambox)).
- **Mini Jambox:** hold the pairing button on the side. This comes from a draft
  guide filed with the FCC for model J2013, taken to be the Mini. It gives no
  hold time or light pattern.

Then pick the speaker from the host's Bluetooth list. To use the control
channel, look up SPP (`00001101-0000-1000-8000-00805f9b34fb`) by SDP and open
RFCOMM to the channel it names.

**Factory reset:** Jawbone documented a "Hard Reset" for the original Jambox
only. With the speaker on and disconnected (light flashing white), press TALK
six times at a quick, even pace. When the light turns red, press and hold TALK
until you hear a short tone and the light flashes red and white. The speaker is
then in pairing mode. Jawbone did not say whether this clears old pairings.

Owners repeat another candidate for the whole range: switch off, hold the Talk / play button, plug in USB power, and release when
the power light glows red
([iFixit](https://www.ifixit.com/Answers/View/618493/How+to+soft-hard+reset+mini+jambox)).
The Mini Jambox's USB recovery bootloader is entered the same way, so this may
only enter update mode rather than clear pairings. Results in the comments are
mixed. The spec says `applicable: unknown` and lists both, unverified.

**Rebinding:** no network binds the speaker, so a new host simply pairs.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes (Classic bond) |
| Security mode | Unknown (SSP not confirmed; legacy PIN `0000` per the vendor guides) |
| Bonding | `required` |
| PIN source | `fixed_default` |
| One central at a time | No: the original Jambox connects to 2 devices at once (Big and Mini not established) |
| One bond at a time | No: the original Jambox remembers up to 8 devices |
| Confidence | Medium: vendor guides, not run here |

The app showed no extra pairing or key exchange on the SPP channel. The
protocol does have an **authentication command (0x12)**, but the app never sends
it in normal operation. Its payload is unknown, and whether any firmware needs
it is untested. The app
can open the SPP socket as an insecure (unencrypted) one. Whether the speaker
accepts that is not established, so the spec says `secure: unknown`.

**Unpairing:** a host can forget the speaker at any time. No way to clear the
speaker's own pairing list is established (see the Hard Reset above).

## Control channel (SPP)

Every request starts with a six-byte header:

| Offset | Size | Field | Notes |
|--------|------|-------|-------|
| 0 | 1 | signature | `0xa0` |
| 1 | 1 | command id | see table |
| 2 | 2 | tag | Client request tag, echoed in the reply. Big-endian. The app's first tag is `0xfeee`: its counter is set to `0xfeed` and incremented before use. |
| 4 | 1 | attribute | `0x00` in ordinary requests |
| 5 | 1 | size | Payload length in **16-bit words** |

A frame is `size * 2 + 6` bytes long, so the largest is 516. There is no
checksum. A version read with the first tag is `a0 01 fe ee 00 00` (derived, not
captured).

A reply has its own six-byte header and does **not** start with `0xa0`:

| Offset | Size | Field | Notes |
|--------|------|-------|-------|
| 0 | 2 | tag | Echo of the request tag, big-endian |
| 2 | 1 | command id | Same as the request; `0x0a` marks a pushed event |
| 3 | 1 | result code | 0 is success |
| 4 | 1 | attribute | `0x00` expected |
| 5 | 1 | size | Payload length in **16-bit words** |
| 6 | size * 2 | payload | For an event: little-endian event id at 6-7, data from 8 |

Match a reply to its request by tag and command id together.

The command ids are listed below. Each name is this project's description of
the command's role, not the app's own identifier.

| Id | Role |
|----|------|
| 0x01 | read version: empty request; the reply has a big-endian u16 version at offset 6 |
| 0x02 / 0x03 | read / write a CSR persistent-store key (the write is **advanced**: a bad key can stop the speaker booting; recovery is a USB reflash) |
| 0x05 / 0x06 | post / cancel a message to the speaker application |
| 0x07 / 0x08 | register / cancel event notifications |
| 0x0a | event notification (speaker to host) |
| 0x0c | reset the control layer |
| 0x0d | read internal data: the request is a little-endian u16 selector (3 = battery millivolts, 4 = battery talk time in minutes or percent); the reply value is a little-endian u16 at offset 6 or, on the newest chip generation, 8 |
| 0x10 | set friendly name |
| 0x11 | configure LED |
| 0x12 | authentication |
| 0x13 / 0x14 | play tone / play voice prompt |
| 0x19 | read file |
| 0x1b | set locator |
| 0x1c | set custom EQ |

The result codes are listed in the spec. 0 means success. The others include
unrecognised command (1), invalid parameter (2), payload-length mismatch (4),
persistent-key write failure (9), DSP not started (23) and not implemented
(25).

The app's settings screens cover LiveAudio, voice and caller-ID announcements,
the tap and shake gesture modes, a paired-device priority list, custom EQ and
the friendly name. Which command carries each setting is not mapped. Holding
both volume buttons toggles LiveAudio with no app: the vendor documents this for
the Big Jambox and for an updated original Jambox, and a third party reports it
for the Mini.

**What would make this `supported`:** one HCI snoop log of the vendor app
reading the version (0x01) and internal data (0x0d) from any Jambox. That
would confirm the header layouts and show whether any firmware wants
authentication.

## Firmware update (USB)

The community's
[unofficial Jambox support page](https://robert.hawdon.net/jambox/) hosts
Jawbone Updater 2.2.5 (Windows and macOS), the recovery updater 1.6.2
(Windows), and the final images for each model and voice, each with an md5
sum. The original Jambox and Big Jambox take `.dfu` files and the Mini Jambox
takes `.jbz` packages.

1. Check the file's md5 sum.
2. Switch the speaker off and connect it by micro-USB.
3. Start the updater from the system tray and choose the local-package update
   from the Big Jambox menu. That menu serves all three models.
4. Pick the file and wait about five minutes, then unplug the speaker and
   switch it on.

Cautions:

- The updater is 32-bit, so it does not run on macOS Catalina or later.
- Updating a Mini Jambox from the Mac updater is reported to brick it. Use the
  Windows updater on native Windows, not in a VM
  ([ruibm.com](https://ruibm.com/2018/07/07/upgrading-jawbone-mini-jambox/)).
- To recover a bricked Mini Jambox, unplug it and switch it off. Hold the
  Talk / play button and plug in USB power while still holding it, then
  reflash.

No firmware path over SPP was identified. Jawbone's own updater service dropped
the original Jambox on 1 May 2015 and kept the Big and Mini.

## Remaining unknowns

- Whether any firmware needs authentication (0x12).
- The payloads of commands other than 0x01 and 0x0d.
- Whether the SPP socket must be secure.
- The Mini Jambox's default name, the MAC prefix, and the SDP record and RFCOMM
  channel of a real unit.
- The chipset of each model, and how the speaker identifies itself on USB in
  update mode.
- Whether the Hard Reset clears the pairing list, and any reset for the Big or
  Mini.
- The pairing window and simultaneous connections on the Big and Mini, and the
  Mini's pairing hold time and light pattern.
- Whether the Mini Jambox exposes any BLE service.
