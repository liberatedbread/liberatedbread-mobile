# LED Sign & Panel Design Apps

A survey of the phone apps used to *design* content for wearable and vehicle LED signs — the
panels on backpacks, hydration packs, hats, masks, shoes, bikes and car rear windows.

These products are a near-perfect fit for this project's thesis. The hardware is durable, cheap
and widely sold; the software is not. The apps are white-labelled OEM builds, typically rated
2.0–3.5, that break on OS updates, demand accounts to draw a bitmap, lose saved designs, and
disappear from the stores when the reseller moves on. A panel with no working app is landfill.

## Why the app matters more than the brand

Almost none of these signs are designed by the company whose name is on the bag. A handful of
Shenzhen OEMs build the controller boards and ship a companion app; resellers rebrand the
finished product. **The app is the real identity of the device.** Two backpacks from unrelated
brands with the same app share a protocol; the same brand across two production runs may not.

The Lunchbox / LEDs 2 RAVE 4 Dream Skin is the textbook case: three generations, three different
apps (LED CHORD → SPOTLED → iLEDColor), with the third swap happening
*mid-production-run* on an otherwise identical-looking product. If you own one, see
[Which Dream Skin do I have?](leds2rave4-lunchbox-led.md#which-dream-skin-do-i-have)

So: identify the app first, then the protocol. When triaging an unknown sign, check the app
listed on the product page (or the app already installed on the owner's phone) before scanning.

## App inventory

### Documented here

| App | Android package | Device family | Transport | Protocol doc |
|-----|-----------------|---------------|-----------|--------------|
| SPOTLED | `com.led.spotled` | Matrix panels for packs, hats, badges, banner signs; Lunchbox Dream Skin 2.0 and early 3.0 | BLE | [SPOTLED LED Panels](spotled-led-panel.md) |
| iLEDColor | `com.led.iledcolor` | Matrix panels; **current** Lunchbox Dream Skin / DreamPanel 3.0 | BLE | [iLEDColor LED Panels](iledcolor-led-panel.md) |
| LED CHORD | `com.spled.pzse` | SP107E SPI pixel controllers; Lunchbox Dream Skin v1. The SP110E uses LED Hue | BLE | [LEDs2Rave4 / Lunchbox](leds2rave4-lunchbox-led.md) |
| LOY SPACE | `com.yskd.loywf` | Full-color LED backpack screens (popled.cn platform) | BLE + Wi-Fi | [AUTOBABA LED Backpack](autobaba-led-backpack.md) |
| NYAN GEAR | `com.nyan.gear` | BLE-only white-label reskin of the LOY SPACE platform | BLE | [Nyan BT Image Controller](nyan-bt-image-controller.md) |
| LED space | `com.yj.led` | YSP-001 Wi-Fi backpack screens, LED vests, LED clothing | Wi-Fi (AP) + BLE | [LED space](led-space.md) |
| LOYPRO | `com.yskj.loypro` | Helmet displays and B3 tail lights | BLE | [LOY / LOYPRO](loypro-led-display.md) |
| iPixel Color | `com.wifiled.ipixels` | Flexible panels and scrolling signs, 32×16 to 448×32 | BLE | [iPixel Color](ipixel-color-led-panel.md) |
| Shining Display | — | 12×48 helmet displays | BLE | [TIRO LED Helmet Display](led-helmet-display.md) |
| XYAO LED | `com.smadom.xyaoled` | 64×16 panels; the handshake is not solved | BLE | [XYAO LED Matrix](xyao-led-matrix.md) |
| CoolLED1248 | `com.jtkj.led1248` | Car/bike/badge/banner signs sold unbranded | BLE | [CoolLEDX / CoolLED1248](coolledx-led-sign.md) |
| iDotMatrix | `com.tech.idotmatrix` | Pixel display panels, 10×10 to 64×64 | BLE | [iDotMatrix](idotmatrix.md) |
| Magic Display | `com.tirohk.magicdisplay` | LED shoes, bags, hats (Quintic QPP, AES-128) | BLE | [Magic Display](magic-display.md) |
| Bluetooth LED Name Badge | `com.yannis.ledcard` | 11×44 mono badges (FOSSASIA "Badge Magic" hardware) | BLE | [Bluetooth LED Name Badge](bluetooth-led-name-badge.md) |
| Shining Mask | `cn.com.heaton.shiningmask` | LED face masks | BLE | [Shining Mask](shining-mask.md) |
| Shining Glasses | `com.icwork.shiningglass` | LED glasses | BLE | [Shining Glasses](shining-glasses.md) |
| Divoom | `com.divoom.Divoom` | Wi-Fi Pixoo displays | Wi-Fi HTTP | [`divoom-pixoo.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/divoom-pixoo.yaml) (spec only) |

## Platform clusters

Apps cluster into a small number of OEM platforms. Recognising the cluster short-circuits most of
the reverse-engineering work.

### popled.cn / LOY SPACE cluster

LOY SPACE (`com.yskd.loywf`), NYAN GEAR (`com.nyan.gear`) and [LED space](led-space.md)
(`com.yj.led`) are all built on the popled.cn backend. Signals: BLE name prefix `YS` or `TL`,
Wi-Fi SSID containing `YS` with default password `12345678`, UDP discovery on port 9090 to
the subnet broadcast `192.168.4.255`, and an `aa 55` framed TLV packet carrying JSON commands.

### SPOTLED and iLEDColor

Both apps have shipped with Lunchbox DreamPanel hardware, but they are **separate protocols**.
[SPOTLED](spotled-led-panel.md) uses service `0xFF20` and spans products from dozens of unrelated
resellers — hats, badges, chest panels, banner signs — so that service is worth probing on any
unknown wearable matrix panel. [iLEDColor](iledcolor-led-panel.md) uses `0xA950`; a tested panel had
no `0xFF20` at all.

### TIRO / Heaton FA02 panels

[iPixel Color](ipixel-color-led-panel.md) and the
[TIRO helmet display](led-helmet-display.md) write to characteristic `0xFA02` and share an OEM.
[iDotMatrix](idotmatrix.md) uses the same characteristic and a similar frame, but other commands.
Do not send one family's commands to another.

### Quintic QPP cluster

Magic Display, Shining Mask and Shining Glasses share the same command characteristics and AES-128
encryption from a bundled `libAES.so`, with different keys and command sets. Magic Display uses the
Quintic service `0xFEE9`, with updates on `0xFEE8`. Not every unit has a Quintic chip: some Shining
Glasses have a Panchip one. Unrelated products advertise `0xFEE9` too, so it is a hint and not proof.

### CoolLED generations

`CoolLED*` is one advertising name across at least seven hardware generations with two protocol
families. The advertisement itself carries panel width, height and colour mode, so a client can
adapt without user configuration — but the generation determines the command table. See the
[CoolLEDX doc](coolledx-led-sign.md).

## Triage checklist for an unknown LED sign

1. **Identify the app.** Product page screenshot, printed insert, or what's on the owner's phone.
   Record the exact package ID — display names are reused freely across unrelated apps.
2. **Scan before connecting.** `./scripts/detect_devices.sh` — capture the advertised local name,
   service UUIDs *and the raw manufacturer data*. Several of these families encode panel geometry
   and colour depth in the advertisement.
3. **Match against the clusters above** before doing any new work.
4. **Prefer asking the device over guessing.** SPOTLED has `GetDisplayInfo`; CoolLEDX puts
   geometry in the advertisement; the popled.cn platform has `{get:"dev_info"}`. Hardcoding a
   resolution from a marketing spec is how a replacement app breaks on the next batch.
5. **Static-analyse the APK** (`./scripts/run_static_target.sh <target>`) for UUIDs, chunk sizes
   and CRC routines. A build with no UUIDs in the decompiled output usually means dynamic setup
   or a cloud-mediated path — escalate straight to a live capture.
6. **Capture connect + upload one small GIF.** That single flow exercises handshake, geometry
   negotiation, chunking and flow control, which is most of what a replacement app needs.

## Common patterns across the category

- **Design happens on the phone.** The panel receives bitmaps or frame sequences, not vector or
  text primitives. A replacement app is a renderer plus a chunked uploader.
- **Flow control is usually device-driven.** Most of these protocols have a continue/ack response
  that gates the next chunk. Ignoring it produces truncated uploads that look like corruption.
  Magic Display is an exception: its app spaces the chunks by time and waits only at the start and end.
- **MTU is a common failure mode.** Never write more than the MTU allows, and do not assume an app
  uses all of it: SPOTLED sends 182-byte writes even when 512 is agreed.
- **No pairing, no auth.** Most of these connect without bonding and accept commands from anyone
  in range. Treat as a privacy consideration for the wearer, not as a protocol obstacle.
- **Accounts are bolted on.** Cloud login typically gates only the content library, not device
  control — which is why local-first replacements are viable for nearly all of them.

## References

- [`python-spotled`](https://github.com/iwalton3/python-spotled) — SPOTLED BLE protocol
- [`coolledx-driver`](https://github.com/UpDryTwist/coolledx-driver) — CoolLEDX BLE protocol
- [FOSSASIA Badge Magic firmware](https://github.com/fossasia/badgemagic-firmware) — open firmware for the 11×44 badges
- [Reverse engineering a Bluetooth LED name badge](http://nilhcem.com/iot/reverse-engineering-bluetooth-led-name-badge) — Nilhcem
- [`offe/mi-led-display`](https://github.com/offe/mi-led-display) — Merkury Innovations Multicolor Matrix BLE protocol
- [`4ch1m/pixoo-rest`](https://github.com/4ch1m/pixoo-rest) — Divoom Pixoo local HTTP API
- [`SomethingWithComputers/pixoo`](https://github.com/SomethingWithComputers/pixoo) — Divoom Pixoo Python library
