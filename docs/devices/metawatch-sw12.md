# MetaWatch Strata and Frame (SW12)

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic (serial port)
> **Manufacturer**: MetaWatch
> **Manufacturer Status**: Abandoned

## Overview

A watch from 2012 with a 96 x 96 black and white screen. The maker published the watch firmware
and an Android app, so the protocol is open. A client can set the time, draw on the screen,
vibrate and hear button presses. This project has not tried it on a watch.

The older MetaWatch Digital (WDS112) uses the same frames but answers the battery and version
questions differently.

Machine-readable spec: `device-specs/devices/metawatch-sw12.yaml`. Where this page and the spec
disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes, pair once |
| Method | `bt_classic_pairing` |
| Passphrase protection | not_applicable (no network) |
| Confidence | high (vendor guide; not replayed) |

1. Turn Bluetooth on in the watch's menu. It turns off by itself after a while.
2. Choose **MetaWatch SW12** on the phone and enter `0000`.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes, code `0000` |
| Bonding | `required` |
| Unpairing | Not described. The guide says the watch will not connect to a new phone |

## Protocol Summary

Serial port `00001101-0000-1000-8000-00805f9b34fb`. Use channel 1 if the watch lists no
services. A frame is `01`, the total length, the message number, options, data and a 2-byte
checksum.

The checksum is a CRC-16 with polynomial `1021` and start `FFFF`. The bits of each input byte are
reversed first. The text `123456789` gives `89F6`. CCITT-FALSE is not the same.

| Message | Use |
|---------|-----|
| `01` | Kind of watch |
| `03` | Versions |
| `56` | Battery. 101 percent means not known |
| `26` | Set the time. The year is big-endian |
| `23` | Vibrate |
| `40`, then `43` | Draw rows, then show them |
| `46`, `47` | Report a button, or stop |
| `34` | A button press from the watch |
| `5D` | Light |

## How sure are we?

**Well supported** (read from the maker's own source): framing, checksum, battery, versions,
time, vibration, drawing and buttons.

**Maybe:**

- The options byte in the update message. The app sends 16 more than the screen number, and the
  newer firmware uses that bit for something else.
- The Bluetooth name. The guide and the firmware differ.
- Whether shipped watches run the published firmware.

**Not known:** how to make a watch forget its phone.

## References

- [MetaWatch-Gen2 firmware](https://github.com/MetaWatchOpenProjects/MetaWatch-Gen2)
- [MetaWatch Manager for Android](https://github.com/MetaWatchOpenProjects/MWM-for-Android-Gen1)
- [PyMetaWatch](https://github.com/travisgoodspeed/PyMetaWatch)
- [SW12 user guide](https://fccid.io/O29-SW12/User-Manual/SW12-User-Guide-1840385)
