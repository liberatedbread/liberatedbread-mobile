# Govee H6101/H6104 TV Backlight

> **Status**: Spec Available (app-derived, untested on hardware)
> **Protocol**: BLE (the H6104 also has Wi-Fi, not documented here)
> **Manufacturer**: Govee (Shenzhen Intellirocks Tech / iHoment)
> **Manufacturer Status**: Active (these two models discontinued)

## Overview

Early camera-driven TV backlights, both discontinued (the app still
carries their modules). A strip behind the set follows the picture a camera
sees, and can also show a fixed colour or follow music. The H6101 is
controlled over BLE only; the H6104 has BLE plus 2.4 GHz Wi-Fi with a cloud
path that is not documented here. They are the odd family out: the **only** Govee
lights on the legacy `0xFFE0`/`0xFFE1` GATT profile — every other family,
from the H6001 bulb to current RGBIC strips, uses service
`00010203-…-1910`. The wire protocol itself is the shared Govee 20-byte
fixed packet. Documented from static analysis of the Govee Home Android app
(v7.5.30) and of one H6101 firmware package (software 1.01.17); no independent on-device capture of this pair is known, so
confidence is medium overall.

Machine-readable spec: `device-specs/devices/govee-h6101-backlight.yaml`.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | H6101, H6104 |
| Radio | H6101: BLE control only. H6104: BLE and 2.4 GHz Wi-Fi |
| Advertised name | `ihoment_H6101_…` / `ihoment_H6104_…`, possibly `Govee_…` or `Minger_…` (all unconfirmed) |
| GATT service | `0000ffe0-0000-1000-8000-00805f9b34fb`. Many unrelated serial modules use it too, so go by the name |
| Manufacturer company ID | `0xEC88` (60552), or `0x88XX` when a version byte leads the payload — match the `88 EC` bytes at offset 0 or 1. App-confirmed as the parser requirement, but unverified on the air for this discontinued pair |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No |
| Method | `ble_direct` |
| Setup AP / advertised name | `ihoment_H610…` |
| Passphrase protection | H6101: not applicable. H6104: unknown (the app sends the Wi-Fi name and password over BLE) |
| Confidence | medium (app-derived; no on-device capture) |

No pairing or bonding: the strips advertise on power-up and accept open
writes from any connected central. Power on, scan, connect, write to
`0xFFE1`.

**Factory reset**: unverified. Switch the strip off and on five times in quick
succession at whatever controls its power. Govee's documentation for its lights says it then flashes and
breathes slowly, ready to be added again. What this erases is not known: the
H6101 also stores its last mode, colour and brightness and a camera flag, and the
H6104 holds Wi-Fi credentials.

**Rebinding**: no bond is held on either model; any central may connect once
the previous one disconnects. The H6101 has no network to rejoin. After a
router change, the H6104 needs its Wi-Fi settings sent again from the app; BLE
control does not depend on them.

## Protocol Summary

Same framing as the rest of the Govee family: 20-byte fixed packets, byte 0
= `0x33` (control) / `0xAA` (query), byte 19 = XOR of bytes 0–18. Write
ACKs echo the command id with payload byte 0 = 0 on success. A keep-alive
`AA 01 00..00 AB` goes out every ~2 s while connected.

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `0000ffe0-…-34fb` | Govee Legacy Backlight Service | Used only by the H6101/H6104 pair (app-confirmed) |
| `0000ffe1-…-34fb` | Control Write/Notify (write, write-without-response, notify) | Single characteristic for commands, ACKs and group-control writes |

Group control in the app writes to `0xFFE1` under `0xFFE0` for these two
models specifically; other families get group writes on the standard
`…2b11` characteristic, with `FFE0`/`FFE1` as fallback only when the `1910`
service is absent.

### Commands

| Packet | Purpose |
|--------|---------|
| `33 01 01 00×16 33` | Power on |
| `33 01 00 00×16 32` | Power off |
| `33 04 <20–254> 00×16 <xor>` | Set brightness (20 = 1 %, 254 = 100 %) |
| `33 05 02 <R> <G> <B> 00×13 <xor>` | Set RGB color (manual mode) |
| `33 05 00 <style> <area> 00×14 <xor>` | H6101 video mode. Style: 0 soft, 2 dynamic. Area: 0 part, 1 all |
| `33 05 00 00 <area> <0–99> 00×13 <xor>` | H6104 video mode. Area as above, then sensitivity |
| `33 05 01 <effect> <sensitivity> <R> <G> <B> 00×11 <xor>` | Music mode. Effect: 0 energic, 1 spectrum, 2 rolling, 3 rhythm. Colour is used by 1 and 2 only |
| `33 05 04 <id> 00×15 <xor>` | H6104 only: built-in scene (one-byte id) |
| `33 08 00×17 3B` | H6101 only: start camera calibration. The ACK arrives before it ends |
| `AA 01 00×17 AB` | Keep-alive / power-state query (response payload byte 0 = power) |
| `AA 04 …` / `AA 05 …` | Query brightness / current mode (payload byte 0 = sub-mode, rest = sub-mode state) |

Sub-modes of `33 05`: `0x00` video, `0x01` music and `0x02` manual RGB on both
models; `0x04` scene and `0x0A` DIY on the H6104 only.

H6104 scene ids: 0 morning, 1 sunset, 4 film, 5 date, 7 romantic, 8 blinking,
9 candlelight, 15 snow (firmware 1.01.35 or later). Do not send a scene to an
H6101: firmware 1.01.17 acknowledges it, stops the current effect and starts
nothing. Do not use `AA 08` as a query on that firmware either, because it
starts a calibration.

### H6101 firmware

From static analysis of the software 1.01.17 package only: the H6101 runs Linux
on a HiSilicon Hi3518E camera chip. Updates arrive over BLE as an unencrypted
archive with an MD5 check; whether a signature is also checked is unknown. The
boot script starts telnet and loads a Wi-Fi driver, but nothing shows that
either can be reached on a real unit.

## Tools Used

- [ ] Static analysis of the Govee Home Android app v7.5.30 (jadx)
- [ ] Community protocol notes for the shared framing (egold555, chvolkmann, blog.coding.kiwi)

## References

- [egold555/Govee-Reverse-Engineering](https://github.com/egold555/Govee-Reverse-Engineering)
- [chvolkmann/govee_btled](https://github.com/chvolkmann/govee_btled)
- [Reverse-engineering Govee smart lights](https://blog.coding.kiwi/reverse-engineering-govee-smart-lights/)

## Contributors

- @kimi - spec from app static analysis
