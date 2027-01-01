# GoodWe Inverter

> **Status**: Spec available, untested against hardware
> **Protocol**: Wi-Fi or Ethernet, Modbus frames on UDP port 8899. Modbus TCP on newer dongles. Bluetooth seen in the app
> **Manufacturer**: GoodWe
> **Manufacturer Status**: Active

## Overview

GoodWe solar and hybrid inverters answer on the home network through their Wi-Fi
or LAN dongle, with no account.

The machine-readable contract is
[`goodwe-inverter.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/goodwe-inverter.yaml).

**Does mine fit?** There are three families with different tables. ET covers ET,
EH, BT and BH. ES covers ES, EM and BP. DT covers DT, MS, D-NS and XS. Letters
inside the serial number give the family, and the spec lists them.

## Finding it

Send the text `WIFIKIT-214028-READ` to UDP port 48899 as a broadcast. The reply is
text with commas: address, MAC, name. Other products with the same Wi-Fi module
may answer too.

## Reading values

| Family | Request on UDP 8899 | Reply |
|---|---|---|
| ET | `F7 03`, register, count, CRC | `AA 55`, then a Modbus reply |
| DT | `7F 03`, register, count, CRC | `AA 55`, then a Modbus reply |
| ES | `AA 55 C0 7F`, command, length, sum | `AA 55 7F C0`, command, length, data, sum |

Start with `AA 55 C0 7F 01 02 00 02 41`. Other families answer it as well. The
CRC is CRC-16/MODBUS with the low byte first.

UDP loses packets, so wait a second and try again. Ask every 30 to 60 seconds.
Some inverters stop sending to the maker's cloud when asked too often.

The newer LAN+WiFi dongle also takes the same registers over Modbus TCP, port 502.

## Changing settings

The spec has work mode, export limit, battery and power settings. All are marked
advanced. They can drain the battery, stop production or break the terms of the
grid connection. Read the old value first.

## Initial setup

| Property | Value |
|---|---|
| Setup required | Yes, once |
| Setup Wi-Fi | `Solar-WiFi` and the end of the serial number |
| Setup password | `12345678` at first |
| Web page sign-in | `admin` / `admin` at first, if there is a web page |
| WiFi Kit-20, WiFi/LAN Kit-20 | Bluetooth, in the SolarGo app |
| Confidence | Medium (manuals) |

**Factory reset**: hold Reload on the dongle for four seconds or longer. This
resets the dongle, not the inverter.

## Pairing

None on the network. For Bluetooth it is not known.

## How sure are we?

**Well supported.** The UDP frames and most readings. They come from the library
that Home Assistant uses, which has recorded replies.

**Maybes.**

- Bluetooth: the app uses the same kind of frame, but nobody has tried it here.
- Some newer dongles wrap UDP in DTLS. How to get in is not known.
- The power setting of the DT family, and what the lowest battery level means on
  ET. Their descriptions start with what is unsure.
- The leakage current scale.

## References

- [marcelblijleven/goodwe](https://github.com/marcelblijleven/goodwe/tree/66dfcdd9cd947bfd799f2bddb40b4e05ba9db6f6)
- [Home Assistant: GoodWe](https://www.home-assistant.io/integrations/goodwe/)
