# BeeWi Bluetooth Toys

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic RFCOMM/SPP
> **Manufacturer**: BeeWi (Voxland SARL)
> **Manufacturer Status**: Abandoned

## Overview

BeeWi's phone-driven cars, helicopters and the Kick Bee robot. Each kind has its own message format. The **BBZ201 car** can be driven. The **helicopter format is not settled**, so do not fly one from this page.

The machine-readable spec is `device-specs/devices/beewi-bt-toys.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Cars | BBZ201, BBZ202, BBZ203, BBZ251, BBZ252 |
| Helicopters | BBZ301, BBZ302, BBZ351 |
| Robot | BBZ150 Kick Bee |
| Service | `00001101-0000-1000-8000-00805f9b34fb` |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `bt_classic_pairing` |
| Passphrase protection | `not_applicable` (no Wi-Fi) |
| Confidence | Medium |

1. Switch the toy on and wait 30 seconds.
2. Pair it and enter `0000`.
3. Open SPP.

**Factory reset:** No reset was found in the guides.

**Rebinding:** A paired host opens SPP again.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | Yes |
| Security mode | `legacy_pin` |
| Bonding | required |
| PIN | `0000` |
| Confidence | medium |

## Protocol Summary

**BBZ201 car.** Send `ff ff` once, then one byte for each change.

| Byte | Meaning |
|------|---------|
| `00` / `01` | Forward stop / go |
| `02` / `03` | Back stop / go |
| `04` / `05` | Left stop / go |
| `06` / `07` | Right stop / go |

**Helicopter.** One message is known, the text `0x14000000040F`, for idle and end
of session. Our notes split a message into direction, throttle, pitch, roll,
trim and fire. Those widths add up to 13 characters, but the message has 14.

## How sure are we?

Nothing here was run on our own hardware.

**Well supported**

- Names, PIN and pairing, from BeeWi's guides.
- The BBZ201 bytes, from one open client.

**Maybe**

- The helicopter message layout. One character is unexplained.
- What the idle message does in flight.
- That the other cars take the same bytes.

**Not known**

- The helicopter message layout.
- The Kick Bee protocol.
- Whether cars other than BBZ201 take the same bytes.
- What any toy sends back. The Kick Bee app shows battery, so something does.
- What a toy does when the link drops.

## References

- [BeeMiniCtrl](https://github.com/jimmckeeth/BeeMiniCtrl)
- [BBZ301 helicopter user guide](https://web.archive.org/web/20120131143444/http://www.bee-wi.com:80/site/user_guides/BBZ301_Multilingual_User_Manual.pdf)
- [BBZ201 car user guide](https://web.archive.org/web/20110920001640/http://www.bee-wi.com:80/site/user_guides/BBZ201_Multilingual_User_Manual.pdf)
- [BBZ150 Kick Bee user guide](https://web.archive.org/web/20130531040949/http://www.bee-wi.com:80/site/user_guides/BBZ150_Multilingual_User_Manual.pdf)
- [BBZ351 helicopter user guide](https://web.archive.org/web/20120617065547/http://www.bee-wi.com:80/site/user_guides/BBZ351_Multilingual_User_Manual.pdf)
