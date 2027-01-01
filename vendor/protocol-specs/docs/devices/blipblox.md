# Blipblox

> **Status**: Spec Available (untested)
> **Protocol**: USB serial and MIDI
> **Manufacturer**: Playtime Engineering
> **Manufacturer Status**: Active

## Overview

Music toys from Playtime Engineering: myTRACKS, SK2, After Dark and the first Blipblox.
They have no radio, no app and no account. You can play them over MIDI, and load new
sounds into three of them.

The machine-readable spec is
[`blipblox.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/blipblox.yaml).

## Hardware

| Property | Value |
|----------|-------|
| myTRACKS | USB-C with MIDI in and out and a serial port for updates, MIDI output socket |
| SK2 and After Dark | MIDI input socket. USB is for power only |
| First Blipblox | MIDI input socket. Cannot be updated |
| USB ids (myTRACKS) | `03EB:ECAD` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `wired` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Plug in the cable. MIDI works at once.

**Factory reset:**

- *myTRACKS settings and sets*: Turn it off. Hold MODE while you turn it on. Press each green button until all are blue. Then hold LOAD SET until it flashes green. To restore the sets too, hold the two Restore Sets buttons shown in the guide until the yellow lights stop blinking.

Settings go back to the defaults. Restoring the sets also removes the sets you made.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| Confidence | Medium |

## Protocol Summary

**MIDI, myTRACKS:** in Single mode it sends the selected track on one channel. In Multi
mode tracks 1 to 4 use four channels in a row and drums the next one. The levers are
control 16 and 22. In Multi mode each volume is control 7 on its own channel.

**MIDI, SK2 and After Dark:** synth on channel 1, drums on channel 2. They follow start,
stop and tempo.

**Uploads, myTRACKS:** open the serial port at 9999999 baud, 8N1, with hardware flow
control. Send a short first file, wait, then send the main file 256 bytes at a time. The
YAML has the waits and the buttons for each upload mode.

**Melody packs, SK2 and After Dark:** 272 SysEx messages and a short end message, with
about half a second between them.

!!! danger "Uploads erase"

    A sound upload replaces all instruments or all sets, also the ones you made. Nobody has
    published a way to copy them off first. A bad firmware file can leave a myTRACKS dead.

## How sure are we?

- **Well supported:** the MIDI numbers and button holds (the maker's guides), and the
  serial settings and waits (the maker's own updater).
- **Fuzzy:** what the numbers at the start of the upload files mean. Our reading, a start
  address and a size, fits most files but not the sets.
- **Not known:** if a myTRACKS answers on the serial port, and the format of the sounds.

## References

- [Owner guides](https://blipblox.com/pages/owners-guides). Guides for myTRACKS, SK2, After Dark and the first Blipblox.
- [myTRACKS product center](https://blipblox.com/pages/product-center-mytracks). New sounds, sets and firmware for myTRACKS.
- [Synthesizer product center](https://blipblox.com/pages/product-center-blipblox-synthesizers). Melody packs for After Dark and SK2.
- [myTRACKS upload fails](https://blipblox.com/blogs/mytracks-theres-a-fix-for-that/upgrades-installation-fail). The maker's recovery steps.
- [SysEx Librarian source](https://github.com/krevis/MIDIApps). A free Mac program that can send melody packs.
