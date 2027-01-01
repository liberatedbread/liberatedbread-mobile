# Yamaha AV receivers (YNCA)

> **Status**: Spec Available (untested)
> **Protocol**: Ethernet/Wi-Fi TCP 50000 or RS-232, text lines
> **Manufacturer**: Yamaha
> **Manufacturer Status**: Active

## Overview

Yamaha receivers from 2010 on take plain text commands over the network or a serial
cable. Yamaha calls this YNCA and wrote a document for installers. It is the simplest
way to control a receiver from before MusicCast. Newer ones also have the
[MusicCast](yamaha-musiccast.md) API.

The machine-readable spec is
[`yamaha-ynca.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/yamaha-ynca.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Models | RX-V from RX-V473, RX-V671 and RX-V867, RX-A from RX-A700, HTR, TSR, CX-A5000 and others |
| Not covered | Receivers from before 2010, such as the RX-V3900 |
| Network | TCP 50000 |
| Serial | 9600 baud, 8N1 |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `wired` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Put the receiver on the network and turn on **Network Standby** in its menu. Without that, you cannot turn it on over the network. Find it by address: YNCA has no search.

**Factory reset:**

- *ADVANCED SETUP menu*: Put the receiver in standby. Hold STRAIGHT and press the power key. Choose INIT in the menu and confirm.

All settings go back to the defaults.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| Confidence | Medium |

One YNCA client at a time. The vendor app uses the XML interface, so both can run. A receiver can also hold a MAC address filter.

## Protocol Summary

A line is `@SUBUNIT:FUNCTION=VALUE` and CR LF. Use `?` to read.

| Line | Effect |
|---|---|
| `@MAIN:PWR=On` | Turn on. `Standby` turns off |
| `@MAIN:VOL=-40.0` | Volume in dB, steps of 0.5 |
| `@MAIN:VOL=Up` | 0.5 dB louder |
| `@MAIN:MUTE=On` | Mute |
| `@MAIN:INP=HDMI1` | Choose an input |
| `@MAIN:BASIC=?` | Read the main state in one go |
| `@SYS:MODELNAME=?` | Model name, and the keep-alive |

- Only **one** client can connect.
- Wait at least 100 ms between commands.
- The receiver hangs up after about 40 silent seconds. Ask the model name every 30.
- It answers a write only if the value changed. Silence is not an error.
- `@RESTRICTED` means not now, or not on this model. `@UNDEFINED` means it does not know the command.
- After a long pause the first command can be lost. Send it twice.

The older XML interface at `/YamahaRemoteControl/ctrl` on port 80 can run at the same
time. The YAML has its form.

## How sure are we?

- **Well supported:** the line format, port, timing and errors. They are in Yamaha's
  document for the 2010 and 2011 models, and an open library agrees.
- **Fuzzy:** later models. They are known from owners' reports, and some functions are
  missing. The RX-V475 refuses scenes, for example.
- **Not known:** which models wake from a network wake-up packet. The vendor app sends one.

## References

- [Yamaha YNCA document for receivers](https://github.com/neutmute/swimbait/files/490848/Yamaha-YNCA-Receivers.pdf). Yamaha's own document for the 2010 and 2011 receivers.
- [ynca](https://github.com/mvdwetering/ynca). Python library with a list of receivers that work.
- [yamaha_ynca](https://github.com/mvdwetering/yamaha_ynca). Home Assistant integration on that library.
- [RX-V685 owner's manual](https://usa.yamaha.com/files/download/other_assets/3/1161703/web_AV17-0164_RX-V685_om_UCRABGLFH_En_D0.pdf). RX-V685 only. Has the Network Standby setting and the ADVANCED SETUP menu.
