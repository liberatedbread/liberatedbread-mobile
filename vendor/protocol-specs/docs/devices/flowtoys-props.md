# Flowtoys Connect Props (capsule 2 / vision) via Connect Bridge

> **Status**: Research
> **Protocol**: BLE (to bridge) + WiFi/OSC (to bridge) + proprietary nRF24 RF (bridge to props)
> **Manufacturer**: Flowtoys
> **Manufacturer Status**: Active

## Overview

Flowtoys LED flow-arts props — capsule 2.0/2.C light engines (podpoi,
capsule poi, staffs, batons) and vision props (vision poi/staff/club/wand) —
do not speak BLE directly. Podpoi count when fitted with a Capsule 2.0 light;
Capsule 1 and podpoi v1 are not confirmed to work, and the Creators props are a
different ESP32/Wi-Fi system. Connect props use a proprietary 2.4 GHz "flowtoys connect"
radio protocol that runs on nRF24L01+-compatible radios. A hardware "connect
bridge" (ESP32 + nRF24, sold as USB or pocket bridge) translates between the
official "flowtoys connect" mobile app and the props. The app talks to
**groups**, not individual props: every prop in a group shares one 16-bit
radio group ID.

Flowtoys commissioned and published the bridge firmware
([benkuper/FlowtoysConnectBridge](https://github.com/benkuper/FlowtoysConnectBridge))
and a companion app
([benkuper/FlowtoysConnect](https://github.com/benkuper/FlowtoysConnect)),
so most of the protocol is documented by open source. The bridge Flowtoys sells
today uses a different BLE service, documented by
[willemolding/flowtoys.py](https://github.com/willemolding/flowtoys.py), whose
author confirmed it on hardware.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | capsule 2.0 / 2.C, vision core props, connect bridge (USB / pocket) |
| Chipset | Bridge: ESP32 + nRF24L01+ (props: nRF24-compatible 2.4 GHz radio) |
| Radio | BLE 4.x (bridge↔phone), WiFi 802.11n (bridge), proprietary 2.4 GHz nRF24 (bridge↔props) |
| FCC ID | — |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | No (BLE to bridge); grouping required before props are addressable |
| Method | `ble_direct` |
| Setup AP / advertised name | BLE: `Flowtoys Bridge` (production) or `FlowConnect <name>` (open firmware); WiFi fallback AP: `FlowConnect <name>` (WPA2, password `findyourflow`) |
| Passphrase protection | plaintext (WiFi credentials sent cleartext over unencrypted BLE) |
| Confidence | medium (published source; not exercised against hardware here) |

Nordic UART is not identity. Use the documented `FlowConnect <name>` or the
production `49550001` service, never bare NUS. Manually select the exact bridge,
then inspect its name and GATT table read-only before sync, configuration or
group commands. The original open firmware has no identification query, so do
not use sync as a probe; community firmware 2.x answers `info`. A Ninebot Z or other bare-NUS peripheral must not
activate this spec.

**Grouping props**: from off, hold the prop button ~10 seconds until the
LEDs flash or turn white. Every prop needs a group, even a single one.
There are 5 fixed "public" groups (IDs 1–5) plus private groups with other
16-bit IDs. How the bridge learns a private group depends on the bridge:

- **Open bridge** (original or 2.0.0 firmware): start sync, then put a prop on
  page 2 mode 1 while it runs. This bridge ignores page 5 mode 1.
- **Production bridge**: press a prop's button five times quickly (page 5
  mode 1). That announces the group the prop is already in.

**Factory reset**: the open bridge stores WiFi credentials, its name and learned
group IDs in ESP32 NVS. On the original firmware, clearing NVS (reflash) is the
only reset. Community firmware 2.0.0 does it with the line
`settings.factoryReset`, then restarts; hold button 1 or it goes back to sleep
(read from its source, not tried on hardware). A prop's group
membership is overwritten by re-grouping (the ~10 s button hold).

**Rebinding to a new network**: in place — send the `n<ssid>,<password>`
command over BLE or the `/wifiSettings` OSC message; no reset needed.

## Protocol Summary

Three hops, any of the first two can drive the third:

1. **BLE → bridge.** Open firmware: Nordic UART Service
   `6e400001-b5a3-f393-e0a9-e50e24dcca9e`; write ASCII commands to
   `6E400002-…`; the app requests MTU 48. The original firmware never sends
   anything on `6E400003-…`; the 2.0.0 BLE build answers there, one line at a time.
   Production bridge: service `49550001-aad5-59bd-934c-023d807e01d5`; write
   21-byte radio packets to `49550003-…`, hear packets on `49550002-…`.
2. **WiFi/OSC → bridge.** Bridge mDNS-advertises `_osc._udp`
   (instance `flowtoysconnect`) and listens for OSC over UDP (firmware
   port 9000; port 8888 takes raw RGB frames, not OSC).
3. **nRF24 RF → props.** 250 kbps, channel 2, 3-byte address
   `{0x01, 0x07, 0xF1}`, CRC-16, no auto-ack; a 21-byte packed sync packet
   per group broadcast at ~30 ms cadence. Any nRF24 node can drive props
   directly with these parameters.

### BLE Services

| UUID | Name | Description |
|------|------|-------------|
| `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | Nordic UART (open bridge firmware) | ASCII command channel |
| `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | NUS RX | **Write-with-response only** in the open-firmware declaration |
| `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | NUS TX | Notifications; sent only by the 2.0.0 BLE build, never by the original firmware |
| `49550001-aad5-59bd-934c-023d807e01d5` | Flowtoys Bridge service (production) | Raw radio packets, see below |

The companion app has separately been observed using no-response writes. That
is client behavior, not evidence for a second RX property bit.

### Production bridge

The bridge passes radio packets along without reading them, so the app builds
each one (layout under [RF sync packet](#rf-sync-packet-bridge-props-21-bytes-packed)).

1. Subscribe to `49550002-…`. Press a prop's button five times quickly, or change
   its mode. A 22-byte notification arrives: one unexplained byte, then the packet.
2. Take the group ID and the counter from it. Props obey a packet only if its
   counter is **higher** than the last one they saw, so send yours with that
   counter plus 1.
3. Write the packet to `49550003-…` without response, three times about 200 ms
   apart, all with the same counter. Leave 50 ms between new packets for a group.

The group ID is big-endian and the counter little-endian. Page and mode count
from 0 here, from 1 on the prop. Pattern packets are confirmed on hardware by
flowtoys.py; the wake and power-off flags are not. There is no battery level,
firmware version or state query, and no known way to address every group at once.

### Community firmware 2.0.0 (open bridge)

Newer firmware for the open bridge replaces the one-letter commands below with
lines such as `all.pattern 3,8`, `group1.brightness 0.5` and `public.orange.wakeUp`,
over USB serial (115200), OSC, and BLE in one build. `info` returns its name,
version and board. It also accepts Art-Net. The spec lists the commands under
`protocol_details.bridge_firmware_2`.

### Commands (original open firmware)

Commands are ASCII strings with decimal comma-separated fields, terminated by
`\n` or `0xFF`. In the reviewed open-firmware revision, the public-group
transmit loop is disabled: **only learned groups are emitted**. Do not infer
production public-group behavior from this source revision.

#### Command: set pattern

`p<group>,<page>,<mode>,<actives>,<hue>,<sat>,<brightness>,<speed>,<density>,<lfo1>,<lfo2>,<lfo3>,<lfo4>`

| Field | Description |
|-------|-------------|
| group | Learned group ID (0 = all learned groups) |
| page, mode | Effect selector (modes are numbered within pages) |
| actives | Bitmask: bit0 LFO, bit1 hue, bit2 sat, bit3 brightness, bit4 speed, bit5 density |
| hue, sat, brightness, speed, density, lfo1–4 | uint8 0–255 |

Solid colour: page 2, mode 7, actives 255, with HSV hue/sat/brightness.

#### Command: wake / power off / sync / configuration

Lowercase `w<group>` wakes and `z<group>` powers off a learned group.
`s<timeout_seconds>` starts RF sync, `S` stops, and `a` forgets learned groups.
`n<ssid>,<password>` sets WiFi credentials; `g<name>,<mode>` sets bridge name
and radio mode; `r` restarts the bridge.

#### OSC equivalents (UDP)

`/wakeUp` (int group, int isPublic), `/powerOff`, `/sync` (float timeout),
`/stopSync`, `/resetSync`, `/pattern` (14 ints: group, isPublic, page, mode,
actives, hue, sat, brightness, speed, density, lfo1–4), `/wifiSettings`
(2 strings), `/globalConfig` (string name, int mode), `/play`, `/stop`,
`/pause`, `/resume`, `/seek` (float), `/rgb/brightness` (float). The OSC
signature retains its `isPublic` field; the open-firmware public-group emission
limitation above still applies.

#### RF sync packet (bridge → props, 21 bytes, packed)

| Offset | Length | Description |
|--------|--------|-------------|
| 0 | 2 | group ID (uint16, byte-swapped on the wire) |
| 2 | 4 | padding/sequence counter (incremented per change) |
| 6 | 4 | LFO values 1–4 |
| 10 | 5 | global hue, saturation, value, speed, density |
| 15 | 1 | active flags (bit per parameter: lfo/hue/sat/val/speed/density) |
| 16 | 2 | reserved |
| 18 | 1 | page |
| 19 | 1 | mode |
| 20 | 1 | separate command flags (adjust, wakeup, poweroff, force_reload, save, delete, alternate); 0x80 has no known meaning, send 0 |

### Wired USB firmware update (reported)

The published desktop updater accepts a `.fwimg` ZIP containing exactly `meta`
(a JSON object with target/version metadata) and `data` (raw firmware). USB HID
uses 64-byte reports, with a zero report-ID byte prepended on host writes and
little-endian fields. `Update` (`0x01`) starts the transfer; `Data` (`0x80`)
carries up to 60 firmware bytes after its four-byte command word. Pad the image
to a multiple of 60 bytes and follow the device's acknowledged write offset.

Props use USB vendor ID `0xF107`, product ID `0x1000` (Capsule 2.0) or `0x1001`
(Vision/Club). A Capsule running normally does not appear on USB. Two read-only
queries report the update state (`0x00`) and the hardware and firmware versions
(`0x10`). The spec has their layouts and the full update order.

Images are listed at `https://updater.flowtoys.com/firmware/index.json` with size
and SHA-256. As of 2026-12-10 the newest are flowOS 2.12 for Capsule revisions D
and E and flowOS 2.10 for Vision revisions C, E and F. An image must match the
prop's hardware revision, except that Capsule C and D accept each other's.

After writing, read the version back before booting the new firmware. If it is
not the image's version, leave the prop in its bootloader and try again. The
updater sends no CRC, so this confirms the version, not every byte.

For Vision/Club, an **advanced** app-mode `AppReset(Bootloader)` request
(command `0xFF`, subject u32le `1`) enters the bootloader. Capsule uses the
vendor's manual button sequence. The product string contains `bootloader` in
update mode. The complete interrupted-update recovery contract remains
**unknown**; do not assume a flash can always be resumed. See the open-source
updater's `brain/FIRMWARE-FORMAT.md` and `brain/HID-PROTOCOL.md`.

## Tools Used

- [x] jadx (official APK decompile) + strings on Flutter `libapp.so`
- [x] Source review of the vendor-published bridge firmware and companion app
- [x] Source review of flowtoys.py (production bridge) and community bridge firmware 2.0.0
- [ ] Our own test against a production bridge (wake and power-off flags, `49550004`/`49550005`)

## References

- [benkuper/FlowtoysConnectBridge — bridge firmware (ESP32/nRF24)](https://github.com/benkuper/FlowtoysConnectBridge)
- [willemolding/flowtoys.py — production bridge protocol and client](https://github.com/willemolding/flowtoys.py)
- [Community bridge firmware 2.0.0](https://github.com/jonglissimo/Flowtoys-Connect-Bridge-Serial-Module)
- [benkuper/FlowtoysConnect — companion Flutter app](https://github.com/benkuper/FlowtoysConnect)
- [jonglissimo/Flowtoy-Connect-Bridge-OSC-Module — Chataigne OSC module](https://github.com/jonglissimo/Flowtoy-Connect-Bridge-OSC-Module)
- [flowtoys support: bridge & app FAQ](https://flowtoys.com/pages/bridge-app)

## Contributors

- Liberated Bread clean-room pipeline — initial research
