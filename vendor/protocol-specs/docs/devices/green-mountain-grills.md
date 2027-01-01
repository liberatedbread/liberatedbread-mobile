# Green Mountain Grills Wi-Fi Pellet Grills

> **Status**: Spec Available (untested by this project)
> **Protocol**: WiFi (ASCII commands and a binary status frame over UDP 8080)
> **Manufacturer**: Green Mountain Grills (Reno, Nevada)
> **Manufacturer Status**: Active. The vendor cloud is up but is not needed on the LAN.

!!! warning "Live fire"
    These commands light and run a wood-pellet fire, and the protocol has no
    password: anyone on the same network can do it. Power-off always runs the
    grill's own fan cool-down, and nothing in this document skips or
    shortens it. Do not unplug a grill to hurry it.

## Overview

Green Mountain Grills (GMG) sell wood-pellet grills and smokers with a Wi-Fi
controller: the Daniel Boone and Jim Bowie (called Ledge and Peak in the
Prime 2.0 generation) and the portable Davy Crockett and Trek. The company
is active. Its cloud gives remote access through "Server Mode", but the
controller also answers a small protocol on the LAN, and hobbyists have
re-implemented it many times since 2016 in Go, JavaScript, Python, Kotlin
and Zig.

The protocol has no encryption, no login and no session. A client sends a
short ASCII command such as `UR001!` to UDP port 8080, and the grill answers
to the sender's port. Status comes back as a binary frame of 36 bytes on
older firmware and 52 bytes on current firmware. Temperatures are 16-bit
little-endian values in °F.

**Server Mode switches the LAN protocol off.** With it on, the grill routes
everything through the vendor cloud and ignores UDP 8080. Only the vendor
app can turn it off again.

## Hardware

| Property | Value |
|----------|-------|
| Models | Daniel Boone, Jim Bowie (Choice / Prime / Prime+); Ledge, Peak, Trek (Prime 2.0); Davy Crockett |
| Radio | Wi-Fi 2.4 GHz. Prime 2.0 controllers also have Bluetooth, which the current app uses for setup. |
| Wi-Fi module | Behaves like a serial-to-Wi-Fi bridge: its own page on HTTP port 80 lists a "Serial 0" socket on port 8080 (one owner's report) |
| Food probes | Two on the Daniel Boone, Jim Bowie, Ledge and Peak; one on the Davy Crockett and Trek |
| Category | `appliance` |
| Companion apps | Green Mountain Grills (legacy, has a LAN mode); GMG Prime (current: direct Bluetooth control in Local Mode, Wi-Fi to the vendor server in Server Mode, firmware updates) |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes. The open-source clients assume the grill is already on Wi-Fi. |
| Method | `softap_udp`: the grill's own network (point-to-point mode), then Wi-Fi mode from the vendor app |
| Grill's own network | The grill sits at a fixed address on its own network (the spec's `softap.gateway_ip`). On legacy and Choice controllers the network name starts with `GMG_` and the passphrase is the digits of the serial number on the back of the grill (vendor guides). The GMG Prime manual describes no such network. |
| Passphrase protection | unknown for the current apps. The 2017 `UH` frame sends it in plain text. |
| Confidence | low |

1. On legacy and Choice controllers, with the grill plugged in and switched
   off, join its own `GMG_...` Wi-Fi network.
2. In the legacy vendor app, choose **Wi-Fi mode** and pick the home 2.4 GHz
   network. Prime 2.0 grills use GMG Prime, whose manual describes only Local
   Mode (Bluetooth) and Server Mode (vendor server); that they also answer on
   the LAN is known from owner reports.
3. In the app's Wi-Fi settings, make sure **Server Mode is off**.
4. Optionally update the firmware from the app. One owner had to step
   through each release in turn, and unplug and retry when the display hung
   on `APP` / `UPD`.
5. Find the grill by broadcasting `UL!` to `255.255.255.255:8080`.

There is one record of a LAN provisioning frame: a 2017 client joined the
grill to the home network by sending `UH`, a zero byte, a length-prefixed
SSID and passphrase, and `!` to the grill's fixed address on port 8080. Nobody has reported it
on a Prime-generation controller, and one 2026 client says no LAN command
does this. The spec records it as an alternative, not the main route.

**Factory reset** (from the vendor's guides, not tried by this project): with
the grill off and its cool-down finished, unplug it, hold the button below,
and plug it back in while holding. The display counts 0 to 999 and then shows
off.

| Model | Button | How long |
|-------|--------|----------|
| Daniel Boone, Jim Bowie (legacy Wi-Fi controllers) | Probe 1 | about 15 seconds |
| Davy Crockett | Food | about 15 seconds |
| Ledge, Peak (Prime 2.0) | Probe 1 | until the count starts |
| Trek (Prime 2.0) | Food | until the count starts |

This returns the control board to its default settings. A legacy grill then
broadcasts its own network again after about 30 seconds. The guides do not
say whether saved Wi-Fi credentials are erased, or what happens to the Wi-Fi
and Bluetooth settings on Prime 2.0. Power-cycling a Prime 2.0 controller
whose Wi-Fi hangs (with the grill switched off) is not a reset.

**Rebinding to a new network**: put the grill back in point-to-point mode and
run Wi-Fi mode again from the app. Whether that needs the old network to
still be up is not reported.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No |
| Security mode | `none` |
| Bonding | `none` |
| One client at a time | Effectively yes: the controller handles one conversation at a time and drops replies when two clients poll together |
| Confidence | medium (many open-source clients, unreplayed here) |

The network is the only gate. The grill hands its serial to anyone who sends
`UL!`, and every command works from any host. Server Mode is not an
authorisation step: it turns the LAN protocol off. If replies go missing,
stop the other poller (Home Assistant, the vendor app in LAN mode) or let
one bridge serve everyone.

## Protocol Summary

### Commands (UDP 8080, ASCII)

Temperature arguments are three decimal digits in °F, zero-padded
(`UF095!`). Command letters are case-sensitive: `UF` is probe 1, `Uf` is
probe 2.

| Command | Meaning | Reply | Spec flag |
|---------|---------|-------|-----------|
| `UL!` | Identify; broadcast for discovery | `GMG` + serial | |
| `UN!` | Firmware string | e.g. `UNJB02SUF0_2.3` | |
| `UR001!` | Status | Binary status frame | |
| `UT<ddd>!` | Grill set point, 150-500 °F | `OK` | |
| `UF<ddd>!` | Probe 1 target, 32-257 °F | `OK` | |
| `Uf<ddd>!` | Probe 2 target, 32-257 °F | `OK` | |
| `UK001!` | Power on (ignite) | `OK` | |
| `UK002!` | Power on, cold-smoke mode | `OK` | |
| `UK004!` | Power off, runs the fan cool-down | `OK` | |

The write reply is an acknowledgement, not a state readout; read the next
status poll to see what happened. Clients retry up to five times with a 1-2 s
timeout, and poll every 5-10 s while the grill is lit and every 60 s when it
is off.

The 150-500 °F clamp is what most clients enforce and is inside every model's
published range. Two newer clients allow 550 °F on Prime-generation grills,
but nobody reports using set points above 500 over the LAN, so the spec stops
there. The controller is not known to reject out-of-range values itself.

### When a command may be sent

The clients that gate control agree on these rules, and the spec records them
under `protocol_details.gmg_udp.client_interlocks`:

- **Power on** only when the power state reads off (0), never during the fan
  cool-down (2).
- **Power off** only when the grill is lit (1 or 3).
- **Grill set point** only while lit (1) and once the grill has reached
  about 150 °F, as the GMG manual advises.
- **Probe targets** written while the grill is off are silently discarded.
- Send each write once and confirm it from the next poll. Never write as a
  side effect of discovery, and never act on a replayed or retained
  automation message at start-up.

### Power-off and the cool-down

`UK004!` stops the auger and keeps the fan running until the firepot is
clear. The power state goes to 2 (fan) and the fire state to 4 (cool down).
Byte 33 counts 75, 50, 0, and the fan stops at 0. The grill then reads off.
Its temperature keeps rising for about a minute after the fire is cut. There
is no command that skips or shortens this, and a client must not imitate one
by cutting power.

### Status frame (`UR001!` reply)

All multi-byte values are little-endian. Temperatures are °F.

| Bytes | Field | Notes |
|-------|-------|-------|
| 0-1 | `UR` | Reject a frame without it |
| 2-3 | Grill temperature | |
| 4-5 | Probe 1 temperature | An empty jack reads 557-609, depending on the grill and jack |
| 6-7 | Grill set point | Kept while off |
| 8 | API version | 5 and 6 seen |
| 9-15 | Stored settings (inferred) | Not parsed |
| 16-17 | Probe 2 temperature | |
| 18-19 | Probe 2 target | 0 = none |
| 20-23 | Profile time remaining | `ff ff ff ff` in every capture |
| 24-27 | Warn state, uint32 | Byte 24 = `0x80` is low pellet; other bits disputed |
| 28-29 | Probe 1 target | 0 = none |
| 30 | Power state | 0 off, 1 on, 2 fan cool-down, 3 cold smoke |
| 31 | Grill mode | 0 in every capture |
| 32 | Fire state | 0 default, 1 off, 2 startup, 3 running, 4 cool down, 5 fail, 198 cold smoke |
| 33 | Fire-state progress | 25 % steps through the current fire state; not a pellet level |
| 34 | Profile end | 0 in every capture |
| 35-40 | Undecoded | A `0x03` at 35 or 40, depending on firmware |
| 41-51 | Firmware text | 52-byte frames only: the `UN!` reply without `UN` and `_` |

Two traps. First, read every temperature as low byte plus 256 times high
byte. The original Home Assistant integration read only the low byte, which
turns 350 °F into 94 °F and the empty-probe value 601 into 89. That is where
the folklore "89 means unplugged" comes from. Second, grills sometimes send
short or headless datagrams. Accept a frame only if it is at least 34 bytes
and starts `UR`, and retry otherwise.

One 2026 client's documentation gives a different layout, with probe 2 at
byte 12 and the power state at 26. It contradicts every test vector and
capture, and the spec does not use it.

### Warnings

Only one warning has been seen on the wire: low pellet, as `0x80` in byte 24,
on three grills. It clears itself when the hopper is refilled. Eight warning
names (fan, auger and igniter overload or disconnect, low voltage, low
pellet) are consistent across clients, but three clients encode them three
incompatible ways. The spec reports `0x80` as low pellet and any other value
raw.

### Newer firmware

- Read `UN!` once at connect. It names the family (`DB` Daniel Boone, `JB`
  Jim Bowie) and the version. Strings seen: `DB020002_1.2`, `DB02SUF0_2.3`,
  `JB02SUF0_2.3`. The app shows versions such as "v7.0 DB API v6".
- Accept 36- and 52-byte status frames alike, and parse by offset.
- If a grill that answered stops answering every retry but is still on the
  network (it answers ping or its port-80 page), Server Mode was probably
  switched on.
- A Trek Prime 2.0 answered the LAN protocol in Wi-Fi mode after a 2025
  firmware update through the GMG Prime app.
- The vendor keeps separate Prime and legacy firmware lines, and the GMG Prime
  app can move original Prime 1.0 units back to legacy firmware. Which line
  answers UDP 8080 is not established.
- A 2017 client sent short commands over TCP 8080. Every later client uses
  UDP, and a 2024 TCP scan of a v7.0 grill found only ports 80 and 8081 open.

### Firmware update

Firmware is updated from the vendor apps. How the image reaches the
controller is not documented, and no LAN command for it is known.

## Open Questions

- What the other seven warning bits look like on the wire.
- Whether the wire stays in °F when the controller displays °C. The GMG Prime
  app's °C/°F setting does change the controller's own unit.
- Whether the control-board reset erases stored Wi-Fi credentials.
- Whether the controller rejects out-of-range set points itself.
- How long the shutdown cool-down runs, per model.
- The profile-time encoding (bytes 20-23) and bytes 9-15, 31 and 34-40.
- Whether the `UH` join works on Prime-era controllers, and how the current
  apps provision Wi-Fi.

## References

- [brandenco/green-mountain-grill](https://github.com/brandenco/green-mountain-grill):
  Go client (Apache-2.0); status byte map, enumerations and test vectors.
- [y3klab/gmg-local](https://github.com/y3klab/gmg-local): Python client (MIT);
  52-byte frames, firmware text, low-pellet bit and four published captures.
- [jwhitby91/gmg_home_assistant](https://github.com/jwhitby91/gmg_home_assistant):
  the original Home Assistant integration.
- [Aenima4six2/gmg](https://github.com/Aenima4six2/gmg): JavaScript client and
  a grill emulator for testing without hardware.
- [FeatherKing/grillsrv](https://github.com/FeatherKing/grillsrv): 2017 Go
  client; the `UH` join frame and the Server Mode observation.
- [alexkrebiehl/gmg-mqtt-bridge](https://github.com/alexkrebiehl/gmg-mqtt-bridge):
  status-gated control rules.
- [Home Assistant community: Green Mountain Grill](https://community.home-assistant.io/t/green-mountain-grill/149007):
  firmware and Server Mode reports, 2019-2026.
- Machine-readable spec:
  `device-specs/devices/green-mountain-grills.yaml`.
