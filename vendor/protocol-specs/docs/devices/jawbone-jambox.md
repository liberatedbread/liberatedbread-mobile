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
   recovered the frame header and the command and result tables. It did not
   recover any command's payload.
2. **Firmware and voice packs over USB.** The community archived Jawbone's
   desktop updater and the last image for every model and voice, and the
   updater flashes them from a local file with no cloud.

The machine-readable spec is `device-specs/devices/jawbone-jambox.yaml`. It is
**identify-only**: a client can find the speaker and open the control socket,
but cannot yet send a command it knows the reply to. Nothing here has been run
against hardware.

## Hardware

| Property | Value |
|----------|-------|
| Models | Jambox (2010), Big Jambox (2012), Mini Jambox (2013) |
| Chipset | CSR BlueCore reported (unconfirmed) |
| Radio | Bluetooth Classic; Mini Jambox is Bluetooth 4.0 (A2DP 1.2, HFP 1.6) |
| FCC ID | Big Jambox V3J-J2011; Jambox V3J-JBE per one manual copy; Mini not recorded |
| Category | `speaker` |
| Companion app | Jawbone (`com.jawbone.companion`, v2.5.13 read); its account sign-in is dead |
| Manual | [Jambox user guide (manuals.plus copy)](https://manuals.plus/m/6e85ca3267f396f8d6f00e007fe4588fb22f3cc0eaa5239de3a81403d3405464), original Jambox only, browser-blocked (403) to scripts |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: ordinary OS Bluetooth pairing |
| Method | `bt_classic_pairing` |
| PIN | `0000` if a host falls back to legacy PIN pairing (owner reports) |
| Passphrase protection | `not_applicable` |
| Confidence | Low: owner reports and manual excerpts, not run here |

Pairing mode, as owners and manual excerpts describe it:

- **Jambox:** slide the side power switch past ON to its top position and
  hold it for about three seconds. The light flashes red and white.
- **Big Jambox:** hold the pairing button until the light flashes red and
  white. If that button has failed, press the J button (leftmost on top)
  seven to ten times quickly and hold it on the last press until the power
  light blinks red and orange
  ([iFixit](https://www.ifixit.com/Answers/View/538264/Alternative+pairing+mode+for+big+jambox)).
- **Mini Jambox:** not recorded from a source this project trusts.

Then pick the speaker from the host's Bluetooth list. To use the control
channel, look up SPP (`00001101-0000-1000-8000-00805f9b34fb`) by SDP and open
RFCOMM to the channel it names.

**Factory reset:** no vendor procedure was found. Owners repeat one candidate:
switch off, hold the Talk / play button, plug in USB power, and release when
the power light glows red
([iFixit](https://www.ifixit.com/Answers/View/618493/How+to+soft-hard+reset+mini+jambox)).
The Mini Jambox's USB recovery bootloader is entered the same way, so this may
only enter update mode rather than clear pairings. Results in the comments are
mixed. The spec lists it as `applicable: unknown` with this one candidate.

**Rebinding:** no network binds the speaker, so a new host simply pairs.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes (Classic bond) |
| Security mode | Unknown (SSP not confirmed; legacy PIN `0000` reported) |
| Bonding | `required` |
| PIN source | `fixed_default` |
| One central at a time | Unknown |
| One bond at a time | Unknown |
| Confidence | Low |

The app showed no extra pairing or key exchange on the SPP channel. The
protocol does have an **authentication command (0x12)**, but its payload is
unknown, and so is whether it must succeed before other commands. The app
can open the SPP socket as an insecure (unencrypted) one. Whether the speaker
accepts that is not established, so the spec says `secure: unknown`.

**Unpairing:** a host can forget the speaker at any time. No way to clear the
speaker's own pairing list is established.

## Control channel (SPP)

Every request starts with a six-byte header:

| Offset | Size | Field | Notes |
|--------|------|-------|-------|
| 0 | 1 | signature | `0xa0` |
| 1 | 1 | command id | see table |
| 2 | 2 | tag | Client request tag, echoed in the reply. The app starts at -275 (`0xfeed`). **Byte order not established.** |
| 4 | 1 | attribute | `0x00` in ordinary requests |
| 5 | 1 | size | Payload length in **16-bit words** |

A frame is `size * 2 + 6` bytes long, so the largest is 516. There is no
checksum. A reply carries the tag, the command id, a result code, the attribute,
the size and a payload. The byte offsets of those reply fields were not
recovered.

The command ids are listed below. Each name is this project's description of
the command's role, not the app's own identifier.

| Id | Role |
|----|------|
| 0x01 | read version |
| 0x02 / 0x03 | read / write a CSR persistent-store key (the write is **advanced**: a bad key can stop the speaker booting; recovery is a USB reflash) |
| 0x05 / 0x06 | post / cancel a message to the speaker application |
| 0x07 / 0x08 | register / cancel event notifications |
| 0x0a | event notification (speaker to host) |
| 0x0c | reset the control layer |
| 0x0d | read internal data |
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
the friendly name. Which command carries each setting is not mapped. On the
Mini Jambox, holding both volume buttons toggles LiveAudio with no app.

**What would make this `supported`:** one HCI snoop log of the vendor app
reading the version (0x01) and internal data (0x0d) from any Jambox. That
would settle the tag byte order, the reply layout and whether authentication
is required.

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

No firmware path over SPP was identified.

## Remaining unknowns

- The tag byte order, and the reply header layout.
- Whether authentication (0x12) gates the other commands.
- Every command's payload.
- Whether the SPP socket must be secure.
- The default friendly names, the MAC prefix, and the SDP record and RFCOMM
  channel of a real unit.
- The chipset of each model, and how the speaker identifies itself on USB in
  update mode.
- A real pairing-list reset, the number of hosts the speaker remembers, and the
  Mini Jambox pairing gesture.
- Whether the Mini Jambox exposes any BLE service.
