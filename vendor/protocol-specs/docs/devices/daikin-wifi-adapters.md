# Daikin Wi-Fi Adapters (BRP069 / BRP072 / BRP084)

> **Status**: Identify-only documentary spec (key=value replies need a dedicated handler; unverified)
> **Protocol**: WiFi (HTTP 80 key=value API; HTTPS 443 with a key on BRP072C; JSON `/dsiot/multireq` on firmware 2.8.0+)
> **Manufacturer**: Daikin
> **Manufacturer Status**: Active. The local API was dropped from the Onecta-generation adapters and only partly restored from firmware 2.8.0.

## Overview

Daikin's plug-in Wi-Fi adapters connect split, multi-split and ducted indoor
units to an app. The same electronics are built into some newer indoor units.
Which adapter you have decides whether any local control exists:

| Generation | Models | Local API |
|------------|--------|-----------|
| Classic | BRP069A41/A42/A43/A45, BRP069B41/B45 (EU), BRP072A42 (AU), BRP072A43 (US) | HTTP on port 80, key=value replies, **no authentication** |
| Key-auth | BRP072C42 (AU, including Zena units); BRP072B per pydaikin | The same API over HTTPS on 443, after registering a terminal UUID with the adapter key |
| Onecta, before firmware 2.8.0 | BRP069C4x, BRP069C8x, BRP084Cxx, Wi-Fi built into newer units | **None.** Answers UDP discovery, returns 404 to every HTTP endpoint. Cloud only |
| Onecta, firmware 2.8.0 and later | The same parts once updated | A different JSON API at `POST /dsiot/multireq`, no credential |

The installed classic adapters are the ones at risk. They still work entirely
on the LAN, but a replacement bought today is an Onecta-era part. That part
may have no local API at all, depending on the firmware it carries. pydaikin
reports one built-in adapter (the Stylish FTXA20C2V1BW) stuck at firmware
2.6.3 with no local API.

Everything here comes from open-source clients:
[pydaikin](https://github.com/fredrike/pydaikin), the library behind Home
Assistant's core `daikin` integration, the integration itself,
[ael-code/daikin-control](https://github.com/ael-code/daikin-control) and
[Apollon77/daikin-controller](https://github.com/Apollon77/daikin-controller).
This project has not driven an adapter.

## Hardware

| Property | Value |
|----------|-------|
| Model Number | See the table above |
| Radio | Wi-Fi 2.4 GHz |
| MAC prefix | Not listed: the sample MACs belong to the Wi-Fi module vendor, whose block covers unrelated products |
| Category | `climate` |
| Companion apps | Daikin Onecta (current); Daikin Online Controller (EU), Daikin Mobile Controller (AU), Daikin Comfort Control (US) (all historical) |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes for a new adapter. One already on Wi-Fi needs nothing for local control |
| Method | `cloud_account`: the Daikin app for the region onboards the adapter |
| Setup AP | SSID beginning `DaikinAP` followed by digits (seen in one pydaikin sample with `adp_mode=ap_run`) |
| Passphrase protection | unknown |
| Confidence | low |

No source read documents how to put a factory-fresh adapter on Wi-Fi without
the vendor app. The adapter has an access-point mode, but the address it
serves on and the request that hands it the home network are not recorded.
That gap is in the spec's `remaining_unknowns`.

**Key-auth adapters (BRP072C42)** need one extra step before the first
request. Choose a random UUID and keep it, written as 32 lowercase hex digits
without dashes. Then send it once over HTTPS with the adapter key:

```
GET https://192.168.1.50/common/register_terminal?key=<adapter-key>
X-Daikin-uuid: 00000000000040008000000000000000
```

Every later request to that adapter carries the same `X-Daikin-uuid` header.
The adapter's TLS is old. pydaikin turns off certificate checks, allows legacy
renegotiation and drops OpenSSL's security level to 0 before it will connect.
Home Assistant calls the key the "API key". Where it is printed is not stated
in the sources read.

**Factory reset**: not documented by any source read. `GET /common/reboot`
only restarts the adapter.

**Rebinding to a new network**: not documented. Plan on onboarding again with
the vendor app.

## Pairing

| Property | Value |
|----------|-------|
| Pairing required | No (classic and firmware-2.8 adapters); key plus terminal UUID on BRP072C |
| Security mode | `none` |
| Bonding | `none` |
| One client at a time | No, but pydaikin sends one request at a time per adapter |
| Confidence | medium |

On the classic API the network is the only gate. Any host on the LAN can
switch the unit and read `/common/basic_info`, whose `id` and `pw` fields
ael-code describes as the cloud account's username and password. Put the
adapters on an isolated network.

## Discovery

Bind UDP **30000** and broadcast the 28 ASCII bytes
`DAIKIN_UDP/common/basic_info` to UDP **30050**. Every adapter answers on
30000 with its basic_info line. That includes Onecta-era adapters with no
local API, which mark themselves with `protocol=DGC`. Home Assistant also
listens for `_dkapi._tcp.local.` over mDNS and confirms a hit with the same
probe, sent unicast. The stable identity is `mac` (12 hex digits); `name` is
percent-encoded.

To tell the dialects apart, pydaikin tries them in this order:

1. With a key: register a terminal over HTTPS.
2. `POST /dsiot/multireq` (firmware 2.8.0+).
3. `GET /common/basic_info` on port 80 (classic).
4. Otherwise, if the discovery reply says `protocol=DGC` with `ver` below
   `2_8`, there is no local API.

## Protocol Summary

### Classic and key-auth adapters

Every call is a `GET` with its arguments in the query string. Every reply is
one line of comma-separated `key=value` fields, starting with `ret=OK`. A
refused value gives `ret=PARAM NG`. Field order is not fixed, so read every
field by key.

| Method | Path | Description |
|--------|------|-------------|
| GET | `/common/basic_info` | Adapter identity: `type`, `ver`, `mac`, `name`, `en_hol`, `led`, `ssid1`, `radio1` (dBm) |
| GET | `/aircon/get_model_info` | Capability flags: `en_frate`, `en_fdir`, `en_fdir2` (split swing), `humd`, `dmnd` |
| GET | `/aircon/get_control_info` | `pow`, `mode`, `stemp`, `shum`, `f_rate`, `f_dir`, plus per-mode memories `dt<n>`, `dh<n>`, `dfr<n>`, `dfd<n>` |
| GET | `/aircon/set_control_info` | Sets `pow`, `mode`, `stemp`, `shum`, `f_rate`, `f_dir`, **all of them on every call** |
| GET | `/aircon/get_sensor_info` | `htemp` (room °C), `hhum` (%), `otemp` (outdoor °C), `err`, `cmpfreq` (Hz) |
| GET | `/common/set_holiday` | `en_hol` 0/1: away mode (units off, schedules suspended) |
| GET | `/aircon/set_special_mode` | `spmode_kind` 0 streamer / 1 powerful / 2 econo, with `set_spmode` 0/1 |
| GET | `/common/get_datetime`, `/common/notify_date_time` | Adapter clock. Unset (`sta=0`) on adapters not connected to the cloud, which breaks the energy endpoints |
| GET | `/aircon/get_week_power`, `/aircon/get_day_power_ex`, `/aircon/get_year_power` | Energy history (daily Wh; hourly 0.1 kWh) |
| GET | `/aircon/get_monitordata` | Diagnostics, hex-encoded ASCII (some adapters only) |
| GET | `/common/register_terminal` | Key-auth adapters only |
| GET | `/common/reboot` | Restart the adapter |

Writes are read-modify-write. Read `get_control_info`, change one field, and
send every other field back. When switching mode, send the target mode's
remembered setpoint, humidity and fan rate (`dt<mode>`, `dh<mode>`,
`dfr<mode>`) if the reply has them. This matters when leaving dry mode, whose
`stemp` reads `M`. Example, switching to heat with `dt4=22.0`, `dh4=0`,
`dfr4=5`:

```
GET /aircon/set_control_info?pow=1&mode=4&stemp=22.0&shum=0&f_rate=5&f_dir=0
```

Off is `pow=0` with the current mode sent back, not a mode.

#### Enum tables (classic and key-auth)

| Field | Values |
|-------|--------|
| `pow` | 0 off, 1 on |
| `mode` | 0, 1, 7 auto · 2 dry · 3 cool · 4 heat · 6 fan only |
| `f_rate` | A auto · B silent (not on every unit) · 3–7 levels 1–5 |
| `f_dir` | 0 off · 1 vertical · 2 horizontal · 3 both (3D) |
| `f_dir_ud` / `f_dir_lr` | Split-swing units (an Australian Alira X): `0` stopped or `S` swinging, per axis, instead of `f_dir` |
| `adv` | empty none · 2 powerful · 12 econo · 13 streamer · `2/13`, `12/13` combined |

Setpoints are degrees Celsius with one decimal. ael-code gives 18–31 in auto,
10–31 in heat and 18–33 in cool. Half degrees work on some units only.
pydaikin falls back to whole degrees after a `PARAM NG`.

### Onecta-era adapters on firmware 2.8.0+

One endpoint, `POST /dsiot/multireq`, with a JSON body. Reads (`op: 2`) go to
`/dsiot/edge/adr_0100.dgc_status` (indoor unit), `adr_0200` (outdoor unit),
`adr_0100.i_power.week_power` and `/dsiot/edge.adp_i` (adapter). Writes
(`op: 3`) carry a tree of `{"pn", "pch"}` nodes down to a leaf `{"pn", "pv"}`.

| Leaf (under `e_1002`) | Meaning |
|-----------------------|---------|
| `e_A002/p_01` | Power: `00` off, `01` on |
| `e_3001/p_01` | Mode: `0300` auto, `0200` cool, `0100` heat, `0000` fan, `0500` dry |
| `e_3001/p_02`, `p_03`, `p_1D` | Cool, heat, auto setpoint: one hex byte, °C × 2 (`34` = 26 °C) |
| `e_3001/p_09`, `p_0A`, `p_26`, `p_28` | Fan rate for cool, heat, auto, fan: `0A00` auto, `0B00` silent, `0300`–`0700` levels 1–5 |
| `e_A00B/p_01` | Room temperature, first byte, whole °C |

The outdoor temperature is `e_1003/e_A00D/p_01`, a little-endian signed value
in half degrees. The spec's `protocol_details.dsiot` has the swing leaves per
mode, the compressor leaves and a worked write.

See `device-specs/devices/daikin-wifi-adapters.yaml` for the full spec.
`tests/test_daikin_wifi_adapters_spec.py` re-parses every example reply. It
rebuilds each set command from the control-info example by the
read-modify-write rule, and checks the hex encodings of the JSON API.

## References

- [fredrike/pydaikin](https://github.com/fredrike/pydaikin) (GPL-3.0), including its sample replies under `docs/sample_requests`
- [Home Assistant: Daikin AC integration](https://www.home-assistant.io/integrations/daikin/)
- [ael-code/daikin-control](https://github.com/ael-code/daikin-control) (GPL-2.0)
- [Apollon77/daikin-controller](https://github.com/Apollon77/daikin-controller) (MIT)
