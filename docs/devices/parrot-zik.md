# Parrot Zik / Zik 2.0 / Zik 3

> **Status**: Spec Available (untested)
> **Protocol**: Bluetooth Classic RFCOMM (vendor service)
> **Manufacturer**: Parrot SA
> **Manufacturer Status**: Abandoned

## Overview

The Parrot **Zik** (2012), **Zik 2.0** (2014) and **Zik 3** (2015) are
wireless noise-cancelling over-ear headphones. Parrot left consumer audio to
make professional drones, and the line and its apps are no longer
maintained. Music and calls use ordinary A2DP and HFP. The settings the app
used to change (noise control, the Concert Hall spatializer, equalizer, head
detection, auto power-off, text-to-speech, flight mode) go over a separate
vendor RFCOMM service. That service needs no account and no cloud.

The spec is `device-specs/devices/parrot-zik.yaml`. It comes from three
open-source clients that agree with each other (Zik_Manager, zik2ctl,
pyParrotZik) and an earlier read of the vendor Android app. This project has
not driven a headset, so treat every fact as reported, not confirmed.

## Hardware

| Property | Value |
|----------|-------|
| Models | Zik 1, Zik 2.0, Zik 3 (the Zik Sport is not covered) |
| Radio | Bluetooth Classic only |
| Control service, Zik 1 | `0ef0f502-f0ee-46c9-986c-54ed027807fb` |
| Control service, Zik 2.0 | `8b6814d3-6ce7-4498-9700-9312c1711f63` |
| Control service, Zik 3 | `8b6814d3-6ce7-4498-9700-9312c1711f64` |
| Parrot OUIs the clients match | `90:03:B7`, `A0:14:3D` (Parrot-wide, not Zik-specific) |
| Last vendor firmware | 1.10 / 2.05 / 3.07 |

The vendor service UUID tells you the generation. The headset's name is
whatever its owner set, so it is no use for identifying the model.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes: ordinary Bluetooth pairing |
| Method | `bt_classic_pairing` |
| PIN | `0000` if the host asks (vendor guide) |
| NFC | Zik 2.0 / Zik 3: touch the phone to the left earcup |
| Connections | One phone at a time (vendor guide, Zik 3) |
| Confidence | Medium; not replayed here |

1. Turn the headset on and pair it from the host's Bluetooth settings.
2. Query SDP on its address for the three control UUIDs. The one that is
   present names the generation and gives the RFCOMM channel.
3. Open RFCOMM to that channel and write `00 03 00` to open the session.
   Read the 3-byte reply.
4. Send `get_software_version`. The major version digit should match the
   generation the UUID named.

**Factory reset:** the firmware has a `/api/system/factory_reset` request,
but no open client sends it, so nobody has documented what it clears. The
spec declares it `advanced`. The vendor guide's own fix is to take the
battery out (Zik 2.0 and Zik 3), which restarts the headset but does not
reset it.

**Rebinding:** a new phone pairs like any headset. Disconnect the old one
first. Nothing in the control protocol is tied to a host.

## Pairing and host support

| Host | Verdict |
|------|---------|
| Android | Compatible (vendor app; Zik_Manager) |
| Linux / BlueZ | Compatible (zik2ctl, pyParrotZik, Zik_Manager) |
| macOS (IOBluetooth) | Compatible (Zik_Manager, several menu-bar apps) |
| Windows | Compatible (Zik_Manager) |
| iPhone / iPad (CoreBluetooth) | **Incompatible**: no RFCOMM API |

An iOS app cannot open this service. CoreBluetooth only does BLE, and the
Zik control link is a Classic RFCOMM stream. The vendor's iOS app probably
went through Apple's MFi accessory framework, which is closed to independent
apps.

## Protocol Summary

Every frame, in both directions, starts with a 3-byte header:

```
length:u16be (whole frame, header included) | type:u8 | payload
type 0x00 open session, 0x01 close, 0x02 acknowledge, 0x80 data
```

Requests are ASCII text with no terminator, shaped like HTTP. Writes use
`GET` too:

```
00 1e 80 "GET /api/system/battery/get"
GET /api/audio/noise_control/set?arg=anc&value=2
GET /api/audio/sound_effect/angle/set?arg=150
```

Replies have four more bytes (`01 01` and a second length) and then an XML
document starting at frame offset 7:

```xml
<answer path="/api/system/battery/get"><system><battery state="in_use" percent="80"/></system></answer>
```

The headset also sends `<notify path="/api/.../get"/>` on its own when a
setting changes (for example after a touch on the earcup). Respond with a
`GET` on that path. Split the stream on the outer length. Do not wait for the
XML to parse, which is what one of the clients does.

| Setting | Request | Models |
|---------|---------|--------|
| Battery | `/api/system/battery/get` (`percent`, `state`; Zik 1 `level`) | all |
| Noise control mode | `/api/audio/noise_control/set?arg=<type>&value=<n>`, type `anc`, `aoc` (street) or `off`, n 1 or 2 | 2.0, 3 |
| Noise cancelling on/off | `/api/audio/noise_cancellation/enabled/set?arg=<true/false>` | Zik 1 |
| Concert Hall | `/api/audio/sound_effect/{enabled,room_size,angle}/set` | all |
| Head detection | `/api/system/head_detection/enabled/set` | all |
| Auto power-off | `/api/system/auto_power_off/set?arg=<minutes>` | all |
| Text-to-speech | `/api/software/tts/enable`, `.../disable` | 2.0, 3 |
| Flight mode | `/api/flight_mode/enable`, `.../disable` | 2.0, 3 |
| Streaming delay | `/api/audio/delay/set?arg=<ms>` | Zik 3 |

The spec lists every request as a ready-to-write byte frame or a template.
It also gives the XML element and attributes each read returns, and the
capability bitmask from `/api/features/get`. The replies are XML, and the
spec's byte-offset vocabulary cannot read XML, so the entities are buttons
and write-only selects. Read current values with the `get_*` commands.

**Firmware:** an upload starts with
`/api/software/download_size/set?arg=<bytes>`. The image then goes in
990-byte packets with an OR/XOR check, and the headset answers each one with
a binary status. The spec gives the packet layout. The upload is `advanced`:
nobody has documented what happens if it is interrupted.

Parrot's support page has broken firmware links, but the last files are still
on its server (checked 2026-12-27):

- [Zik 2, version 2.05](https://www.parrot.com/assets/s3fs-public/2021-09/zik_release_2.05.plf)
- [Zik 3, version 3.07](https://www.parrot.com/assets/s3fs-public/2021-09/zik_3_release_3.07.plf)

Keep a copy if you own one of these. The spec has their sizes and hashes.

## References

- [lainwir3d/Zik_Manager](https://github.com/lainwir3d/Zik_Manager) (GPL-3.0, Zik 1/2.0/3)
- [kradhub/zik2ctl](https://github.com/kradhub/zik2ctl) (LGPL-3.0, Zik 2.0/3, firmware path tables)
- [m0sia/pyParrotZik](https://github.com/m0sia/pyParrotZik) (Python, Zik 1/2.0/3)
- [Parrot Zik 3 user guide (archived PDF)](https://web.archive.org/web/20190718172805/https://www.parrot.com/files/s3fs-public/firmware/zik-3-app_manual_uk.pdf)
- [Parrot Zik support page](https://www.parrot.com/en/support/documentation/zik)
