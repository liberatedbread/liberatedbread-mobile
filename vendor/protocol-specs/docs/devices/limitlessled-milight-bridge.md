# LimitlessLED / Mi-Light WiFi Bridge (legacy)

> **Status**: Complete (discovery + transport hardware-verified; command tables from public docs)
> **Protocol**: WiFi (UDP/TCP 8899 legacy byte protocol; UDP 48899 discovery)
> **Manufacturer**: LimitlessLED / Mi-Light (Futlight)
> **Manufacturer Status**: Abandoned

## Overview

The LimitlessLED/Mi-Light WiFi bridge relays LAN commands to 2.4 GHz RF bulbs
(RGB, dual-white, RGBW, RGBW/WW-CW). It was sold 2012–2017 under many brands
(LimitlessLED, Mi-Light, Easybulb, applight, …) and its protocol was published
by the vendor and is now community-maintained prior art. This spec covers the
legacy v1–v5 generation — the one verified live on our LAN — and includes the
v6 ("iBox") layout for recognition only.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | WiFi Bridge v1–v5 (observed unit reports module `HF-LPB130`) |
| Chipset | Shanghai High-Flying WiFi module (HF-LPB1xx) + MCU + PL1176/LT8900-class 2.4 GHz transceiver |
| Radio | WiFi 802.11n (2.4 GHz) + proprietary 2.4 GHz RF to bulbs |
| FCC ID | — |

Observed unit: `192.0.2.194`, MAC `34:EA:E7:AA:BB:CC` (OUI Shanghai
High-Flying), TCP 8899 open, HTTP admin on :80 behind Basic auth.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes (bridge must join home WiFi) |
| Methods | `softap_http` (web page; not on v4.0), `softap_udp` (AT commands on UDP 48899) |
| Setup AP / advertised name | open AP named `milight*` / `HF-*`; bridge at `10.10.100.254` |
| Passphrase protection | plaintext (web UI form posts, Basic auth with default `admin`/`admin`; or AT commands) |
| Confidence | medium (public vendor docs; not re-run against our unit) |

Join the setup AP, browse to `http://10.10.100.254`, set Work Mode to STA,
choose the home SSID, enter its passphrase (WPA2PSK/AES), restart. Then
rediscover on the home LAN by broadcasting `HF-A11ASSISTHREAD` (or
`Link_Wi-Fi` on older firmware) to UDP 48899 — the reply is a CSV line
`ip,mac,module`.

The web page depends on the generation: v3 serves it at `/home.html`, the
vendor disabled it on v4.0, and the v5 admin tool offers to open it.

**Without the web page** (documented for v4.0, not tried here): join the setup
AP and send ASCII datagrams to UDP 48899. Send `Link_Wi-Fi`, then `+ok`, then
these commands, each ending in CR and answered with `+ok`:

```text
AT+WSSSID=<ssid>
AT+WSKEY=WPA2PSK,AES,<passphrase>
AT+WMODE=STA
AT+Z
```

`AT+Z` restarts the bridge; `AT+Q` leaves command mode without a restart. The
passphrase goes in the clear. The published source disagrees with itself on the
line ending (CR, CRLF and LF all appear).

**Bulb pairing**: power the bulb, then send the target zone's ON command
within 2 s (3 s on v6); the bulb flashes to confirm. To unlink, hold the
group's ON button within 2 s of powering the bulb, which clears it from all
groups. No datagram for the hold is published. Pressing ON five times within
3 s comes from a later MiBoxer controller manual, not the legacy bridge docs.
(Public docs; not hardware-verified here.)

**Factory reset**: restore from the module web UI's management page where there
is one (or the hardware reset button where exposed); the module falls back to AP mode. Bulb
pairings generally survive. Confidence: low.

**Rebinding to a new network**: possible in place from the web UI (AT commands
on v4.0), but the module only hosts its setup AP while it cannot see its configured network —
power-cycle the bridge with the old SSID gone and it falls back to AP mode.

## Protocol Summary

### Discovery (hardware-verified 2026-08-19)

Broadcast ASCII `HF-A11ASSISTHREAD` to UDP 48899 → reply
`192.0.2.194,34EAE7AABBCC,HF-LPB130` from source port 48899. The older probe
`Link_Wi-Fi` got no reply from this unit (its firmware answers only the HF-A11
string). The v6 session handshake on UDP 5987/8899 is **not** answered by this
unit — it is a legacy-generation bridge.

The discovery reply does not say which generation a bridge is. To find out,
send the v6 session request to UDP 5987
(`protocol_details.limitlessled_protocol.v6.generation_check`). A 22-byte reply
starting `28 00 00 00 11 00 02` means v6. Silence means legacy, or no bridge.
The v6 side comes from the published documents and has not been seen here.

### Legacy commands (v1–v5, port 8899)

Port 8899 applies from v3.0. v1/v2 used UDP 50000, and the port is configurable.

Every command is 3 bytes: `<cmd> <arg> 0x55` (`arg` = 0x00 except brightness
and colour). No acknowledgements — repeat ~3× with ≥100 ms spacing.

#### RGBW bulbs

| Command | Bytes | Notes |
|---------|-------|-------|
| All on / off | `42 00 55` / `41 00 55` | |
| Zone 1–4 on | `45/47/49/4B 00 55` | |
| Zone 1–4 off | `46/48/4A/4C 00 55` | |
| White | ON, then the same byte plus 0x80, 100 ms later | all: `42` then `C2`; zones: `45/C5`, `47/C7`, `49/C9`, `4B/CB` |
| Set color | `40 <hue> 55` | wheel starts at violet: 0x00 violet … 0xB0 red … 0xF0 lavender |
| Set brightness | `4E <lvl> 55` | 0x02–0x1B, applies to last-addressed zone |
| Disco cycle / faster / slower | `4D / 44 / 43 00 55` | |
| Night mode | OFF, then the same byte plus 0x80, ~100 ms later | e.g. `46 00 55` then `C6 00 55`; docs mark it not implemented on bridge 3.0, a later entry says it works |

#### Dual-white bulbs

| Command | Bytes |
|---------|-------|
| All on / off | `35 00 55` / `39 00 55` |
| Zone 1–4 on / off | `38/3D/37/32` / `3B/33/3A/36` (+`00 55`) |
| Warmer / cooler | `3E 00 55` / `3F 00 55` |
| Brightness up / down | `3C 00 55` / `34 00 55` |
| Full brightness | ON, then the same byte plus 0x80, 100 ms later (all: `35` then `B5`) |
| Night mode | OFF, then the same byte plus 0x80, 100 ms later (all: `39` then `B9`) |

#### RGB bulbs (sold until January 2014)

One zone only. Link by sending `25 00 55` within 2 s of powering the bulb.

| Command | Bytes |
|---------|-------|
| On / off | `22 00 55` / `21 00 55` |
| Brightness up / down | `23 00 55` / `24 00 55` |
| Disco faster / slower | `25 00 55` / `26 00 55` |
| Mode next / previous | `27 00 55` / `28 00 55` |
| Set color | `20 <hue> 55` |

### HTTP Endpoints

| Method | Path | Description |
|--------|------|-------------|
| GET | `/` | Web admin; 401 Basic realm `USER LOGIN` (defaults `admin`/`admin` per docs, not tried) |

## Tools Used

- [x] Python UDP/TCP probes against the live bridge (scripts + transcripts held
  in the maintainers' private research workspace, not committed here)
- [x] Public protocol docs (see References)

## References

- [LimitlessLED developer documentation mirror (legacy + v6)](https://github.com/BKrajancic/LimitlessLED-DevAPI/blob/master/LimitlessLed_Dev_Markdown.md)
- [python-ledcontroller (legacy byte tables)](https://github.com/ojarva/python-ledcontroller)
- [Home Assistant limitlessled integration](https://www.home-assistant.io/integrations/limitlessled/)

## Contributors

- Liberated Bread clean-room project — live probe + spec (2026-08-19)
