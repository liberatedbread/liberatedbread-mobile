# Jabra Elite 10 earbuds

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic
> **Manufacturer**: Jabra (GN Audio)
> **Manufacturer Status**: Active

## Overview

Wireless earbuds with noise cancelling. A phone that is paired with them can switch between
noise cancelling, HearThrough and off, and read the charge of each bud and of the case.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Confidence | low |

**Factory reset** (not tried here):

1. Put both buds in the case.
2. Hold the left and right bud buttons together for 10 seconds, until the LED in the case flashes pink.
3. Close the lid for 5 seconds.

Clears the list of paired devices and all settings. Remove the old pairing on the phone too.

## Pairing

Pairing required: Yes. Security mode: `just_works`. The app uses the bond the phone already has.

## Protocol Summary

### Frame

`04 09`, number, kind, topic, data. Answers start with `09 04`. There is no length and no
checksum. Kinds are `47` read, `88` write and `8a` for pushed changes.

| Topic | Meaning |
|---|---|
| `13be` | Sound mode |
| `1202` | Battery |
| `0200`, `0201`, `0203` | Name, serial number, firmware |

See `device-specs/devices/jabra-elite-10.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: mode and battery frames (the client's author checked them against the vendor app on one pair, firmware 4.6.0)
- **Maybe**: RFCOMM channel 29: no service record name is known, so a firmware update could move it
- **Maybe**: other Jabra models, and the Gen 2, may not answer to this at all
- **Unknown**: Equaliser topic.
- **Unknown**: Start-up UUID of the serial channel.
- **Not tested**: none of this was run on a device by this project.

## References

- [pLum0/JabraLibre](https://github.com/pLum0/JabraLibre)
- [Elite 10 user manual](https://www.jabra.com/_/media/Jabra_VXi_Product-Documentation/Jabra-Elite-10/User-Manuals/RevB/Jabra-Elite10-User-Manual_EN_English_RevB.pdf)
