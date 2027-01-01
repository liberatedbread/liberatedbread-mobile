# KEF LS50 Wireless and LSX (first generation)

> **Status**: Spec Available (untested)
> **Protocol**: Wi-Fi (TCP 50001)
> **Manufacturer**: KEF
> **Manufacturer Status**: Active

## Overview

First-generation wireless speakers from KEF. They take short binary messages on TCP port 50001,
without a login. The second generation (LS50 Wireless II, LSX II, LS60) is different and not
covered.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `softap_http` |
| Confidence | medium |

**Factory reset** (not tried here):

1. Press the reset button in the small hole on the back of the master speaker with a pin. Press time was not noted.

Forgets the Wi-Fi network and settings.

## Pairing

Pairing required: No. Security mode: `none`. No login. Anyone on the network can control the speakers.

## Protocol Summary

### Messages

- Read: `47`, register, `80`.
- Write: `53`, register, `81`, value.
- The value is the fourth byte of the answer.

Register `25` is the volume, 0 to 100, with the top bit as mute. Register `30` holds the source,
the standby time and the power in one byte, so read it before you write it.

!!! warning
    Nothing stops a client from setting the volume to 100. Put a limit in your own code.

See `device-specs/devices/kef-ls50-wireless-lsx.yaml` for the full machine-readable spec.

## How sure are we?

- **Well supported**: port 50001, the three-byte read and the write frame
- **Well supported**: volume, mute and source values, which both vendor apps use
- **Well supported**: the equalizer registers and their steps
- **Maybe**: the meaning of two bits of the sound mode register
- **Maybe**: port 10100 with the play, next and previous codes is the app's second channel; the app was not seen to need it for volume or source
- **Unknown**: Scale of the balance register.
- **Not tested**: none of this was run on a device by this project.

## References

- [basnijholt/aiokef](https://github.com/basnijholt/aiokef)
- [Home Assistant KEF integration](https://www.home-assistant.io/integrations/kef/)
- [LSX owner's manual](https://assets.kef.com/documents/lsx/lsx-owners-manual.pdf)
- [LS50 Wireless quick start](https://assets.kef.com/pdf_doc/ls50w/LS50W-QSG.pdf)
