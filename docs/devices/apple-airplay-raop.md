# AirPlay receivers (RAOP)

> **Status**: Identify-only (untested)
> **Protocol**: Wi-Fi/Ethernet, mDNS and RTSP
> **Manufacturer**: Apple and others
> **Manufacturer Status**: Active

## Overview

Speakers, TV boxes and receivers that play from Apple devices. This spec finds them and
says what they are. It does **not** stream.

AirPlay is a shared platform, so this is the last choice, for a receiver that no other
spec names. An AirPort Express also has a control protocol of its own: see
[AirPort base stations](apple-airport-acp.md).

The machine-readable spec is
[`apple-airplay-raop.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/apple-airplay-raop.yaml).

## Hardware

| Property | Value |
|----------|-------|
| Sound | `_raop._tcp`, name `<12 hex digits>@<speaker name>` |
| Video and AirPlay 2 | `_airplay._tcp` |
| Port | Take it from the SRV record. 7000, 5000 and 49152 are all in use |
| Identity | `deviceid` in the TXT record |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `none` |
| Passphrase protection | `not_applicable` |
| Confidence | Medium |

Nothing to do for finding it. Each maker has its own way to put the receiver on the network.

**Factory reset:**

- *AirPort Express*: Hold the reset button with the end of a paper clip for ten seconds.
- *Apple TV, 1st and 2nd generation*: Hold Menu and Down on the remote for about six seconds, until the light blinks fast.

Depends on the receiver. An AirPort Express loses all its settings, its network name and its passwords.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `app_layer` |
| Bonding | `none` |
| Confidence | Medium |

Not for finding. To stream, a receiver may ask for a password or a PIN, or use a pairing like HomeKit. The flags tell which.

## Protocol Summary

**Model:** `model` in `_airplay._tcp`, or `am` in `_raop._tcp`. `AirPort10,115` is the
2012 AirPort Express, `AudioAccessory5,1` a HomePod mini. The YAML has the list.

**Features:** `features` or `ft` holds 64 bits as `0xLOW,0xHIGH`. The low word comes
first. `fex` has the same bits in base64. It is AirPlay 2 if bit 38 or bit 48 is set.

**State:** `flags` or `sf`. Bit 3 asks for a PIN, bit 7 for a password, bit 17 means
it is playing now.

**More details:** AirPlay 2 receivers answer `GET /info RTSP/1.0` with no login. Older
video receivers answer `GET /server-info` over HTTP. Old sound-only ones answer neither.

## How sure are we?

- **Well supported:** the record names, the number formats and the two requests. Three
  open projects agree and have samples from real receivers. We have no capture of our own.
- **Sources disagree** on the names of feature bits 26, 30, 38, 48 and 50. Use the numbers.
- **Fuzzy:** the 2008 AirPort Express. No source has a sample of it. And the model is only
  what the receiver says: software can use any name.
- **Left out:** the parts of streaming that need keys from Apple hardware.

The worked examples are checked by
[`test_apple_airplay_raop_spec.py`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/tests/test_apple_airplay_raop_spec.py).

## References

- [pyatv](https://github.com/postlund/pyatv). A scanner and player for Apple TV and AirPlay, with protocol notes.
- [AirPlay protocol notes](https://github.com/openairplay/airplay-spec). Tables of keys, bits and requests.
- [shairport-sync](https://github.com/mikebrady/shairport-sync). An open-source receiver. Shows what a receiver sends.
- [AirPort Express setup guide (2008)](https://cdsassets.apple.com/live/6GJYWVAV/user/ma431_airport_express_setup_guide.pdf). AirPort Express A1264. Has the reset steps.
- [Apple TV setup guide (2nd generation)](https://cdsassets.apple.com/live/6GJYWVAV/user/ma1555_apple_tv_2nd_gen_setup_guide.pdf). Apple TV 2nd generation only. Has the reset steps.
