# Tuiss SmartView and Bliss Motorised Blinds

> **Status**: Spec Available (untested)
> **Protocol**: BLE
> **Manufacturer**: Hunter Douglas Europe

## Overview

Battery blinds sold as Tuiss SmartView in the UK and Bliss in Europe. A client
can move them, stop them, and read position and battery. No hub or account is
needed.

## Initial Setup

Look for a name made of `HD` or `TS` and four digits. Connect, subscribe and
write `login`. The app uses the same password, `xxxxxx`, on every blind.

**Factory reset**: `factory_reset` erases the end stops, password, timers and
remotes.

## Protocol Summary

| UUID | Role |
|------|------|
| `00010203-0405-0607-0809-0a0b0c0d1910` | Service, also used by other products |
| `00010405-0405-0607-0809-0a0b0c0d1910` | Commands |
| `00010304-0405-0607-0809-0a0b0c0d1910` | Replies |

| Bytes | Effect |
|-------|--------|
| `ff 03 03 03 03 78 78 78 78 78 78` | Log in |
| `ff 78 ea 41 cf 03 01` | Up |
| `ff 78 ea 41 1f 03 01` | Down |
| `ff 78 ea 41 5f 03 01` | Stop |
| `ff 78 ea 41 bf 03` + u16 | Go to, 0 (up) to 1000 (down) |
| `ff 78 ea 41 d1 03 01` | Read status |

A status reply starts `ff 01 02 03 d1`. Byte 5 holds the flags and the battery.
Bytes 7 and 8 hold the position.

## How sure are we?

- **Read in the app's code**: all the commands and the status reply.
- **Maybe**: the `d2` reply.
- **Unknown**: the timer record, and whether the service is advertised.
- We have not moved a blind.

## References

- [pink88/Tuiss2HA](https://github.com/pink88/Tuiss2HA)
- [Bliss smart blinds](https://www.bliss-smartblinds.com/home_en)
- [Tuiss SmartView quick-start guide](https://www.blinds-2go.co.uk/content/instructions/smartview-quick-start-guide.pdf)
- [Bliss RW5 remote manual](https://motorisation.hde.nl/hd/bliss/imgs/Bliss%C2%AE%20remote%20control%20model%20RW5%201.2%20English%20US.pdf)
- [Bliss M25T EOS Xcel motor sheet](https://motorisation.hde.nl/hd/bliss/imgs/Bliss%C2%AE%20M25T%20EOS%C2%AE%20Xcel%20motor%20specification%202.0%20English%20-%20US.pdf)

See `device-specs/devices/hunter-douglas-tuiss.yaml` for the full spec.
