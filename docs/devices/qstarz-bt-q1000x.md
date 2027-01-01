# Qstarz BT-Q1000X

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic SPP (NMEA text)
> **Manufacturer**: Qstarz International
> **Manufacturer Status**: Line discontinued

## Overview

A pocket GPS receiver and track logger from about 2008. Over Bluetooth it sends standard NMEA
text once a second. The stored track is normally read over USB.

Machine-readable spec: `device-specs/devices/qstarz-bt-q1000x.yaml`. Where this page and the
spec disagree, the spec wins.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Pairing only |
| Name | `Qstarz GPS` |
| Code | `0000` |
| Confidence | medium |

1. Slide the switch to NAV or LOG. The blue light stays on.
2. Pair with `Qstarz GPS` and type `0000`.
3. Open the serial port. Text starts by itself, and the blue light flashes every 2 seconds.

NAV sends positions only. LOG also records the track.

**Factory reset**: take the battery out for 5 minutes. The guide says this returns the GPS to
once a second. It does not say whether tracks or pairings are lost.

## Pairing

A fixed code, `0000`. An iPhone cannot use this device, because iOS gives apps no access to
the Bluetooth serial port.

## Protocol Summary

Positions arrive as GGA, GSA, GSV and RMC lines. Each line ends with a star and the XOR of the
bytes between `$` and `*`, as two hexadecimal digits.

| Command | Use |
|---------|-----|
| `$PMTK605*31` | Firmware and model |
| `$PMTK182,5*20` | Stop logging |
| `$PMTK182,4*21` | Start logging |
| `$PMTK182,2,2*39` | Which fields are logged |
| `$PMTK182,2,7*3C` | Logger state |
| `$PMTK182,2,8*33` | Flash used |
| `$PMTK182,7,<address>,<length>` | Read stored data |
| `$PMTK182,6,1*3E` | **Erase every track** |

A good answer is `$PMTK001,182,<number>,3`. The spec also holds the layout of the stored file.

## How sure are we?

**Well supported**: the name, the code, the lights and the NMEA text, from the maker's guide.
The file layout and commands are used by GPSBabel over USB.

**Maybe**: the logger commands over Bluetooth. Reading the track that way is said to be
possible, but the maker does not support it and nobody here has tried.

## References

- [Quick guide](https://www.qstarz.com/download/BT-Q1000X-Quick%20Guide-V3.pdf)
- [GPSBabel MTK formats](https://www.gpsbabel.org/htmldoc-development/fmt_mtk.html)
- [BT747](https://www.bt747.org/)
