# Neurio W1-HEM / Generac PWRview Home Energy Monitor

> **Status**: Spec Available, untested against hardware
> **Protocol**: Wi-Fi, read-only HTTP/JSON on port 80 (`GET /current-sample`)
> **Manufacturer**: Neurio Technology (acquired by Generac, 2019)
> **Manufacturer Status**: Abandoned. Generac ended support for the W1-HEM and the PWRview app on 2025-03-10

## Overview

The Neurio Sensor W1 is a whole-home energy monitor. It sits in the main breaker
panel, with up to four split-core current transformers (CTs) and a voltage
cable, and reports over 2.4 GHz Wi-Fi. Generac sold it as the **PWRview Home
Energy Monitor**. Model codes are W1 / W1-HEM (stock kit), W1-S (solar expansion
kit) and W1-3P (three-phase expansion kit).

Generac ended support and pulled the app from the stores, so the cloud
dashboards, history and appliance disaggregation are gone. The sensor's
**local** endpoint was never part of the cloud. Neurio documented it in the
"Sensor Local Access" section of its developer docs, and it keeps working with
the sensor cut off from the internet.

The machine-readable contract is
[`neurio-w1-hem.yaml`](https://github.com/liberatedbread/liberatedbread-protocol-specs/blob/main/device-specs/devices/neurio-w1-hem.yaml).
It is built from the vendor docs and manuals, an open-source Python client, a
community Hubitat driver and reply bodies owners posted. No sensor was
contacted for this spec.

!!! warning "Panel work"

    The sensor, its CTs and its voltage taps are inside the main breaker panel,
    rated to 240 V line-to-neutral. Installing, moving or removing it is work
    for a qualified electrician. Reading it over Wi-Fi needs none of that.

## Hardware

| Item | Detail |
|---|---|
| Ports | One voltage port (phase A black, B red, C blue, neutral white) and four CT ports. CT 1 pairs with phase A, CT 2 with B, CT 3 with C |
| Kit | Stock kit has two CTs, for split phase. The expansion kits use CTs 3 and 4 |
| Radio | Wi-Fi 802.11b/g/n, 2.4 GHz only |
| Measurement | 1 Hz, 1 W / 1 Wh resolution, 1% accuracy (vendor figures) |
| Ratings | 110–240 VAC, 50/60 Hz, 2 W |
| Regulatory | FCC ID W72-W1, IC 8253A-W1 |
| Feedback | A buzzer (no screen). See [Initial setup](#initial-setup) |

## Reading the sensor

```bash
curl -s http://192.168.1.50/current-sample
```

This is plain HTTP on port 80. It takes no query string, no body and no
credentials. The reply is one JSON object:

```json
{
  "sensorId": "0x0000AABBCCDDEEFF",
  "timestamp": "2026-01-02T03:04:05Z",
  "channels": [
    {"type": "PHASE_A_CONSUMPTION", "ch": 1, "eImp_Ws": 3600000000, "eExp_Ws": 0, "p_W": 640, "q_VAR": 80, "v_V": 120.5},
    {"type": "PHASE_B_CONSUMPTION", "ch": 2, "eImp_Ws": 7200000000, "eExp_Ws": 0, "p_W": 900, "q_VAR": -20, "v_V": 121.0},
    {"type": "CONSUMPTION", "ch": 3, "eImp_Ws": 10800000000, "eExp_Ws": 0, "p_W": 1540, "q_VAR": 60, "v_V": 120.75}
  ],
  "cts": [
    {"ct": 1, "p_W": 640, "q_VAR": 80, "v_V": 120.5},
    {"ct": 2, "p_W": 900, "q_VAR": -20, "v_V": 121.0},
    {"ct": 3, "p_W": 0, "q_VAR": 0, "v_V": 0.0},
    {"ct": 4, "p_W": 0, "q_VAR": 0, "v_V": 120.9}
  ]
}
```

(The values above are made up. The sensor ID is a placeholder.)

| Field | Meaning |
|---|---|
| `sensorId` | `0x` followed by 16 hex digits. It identifies one unit, so don't publish yours |
| `timestamp` | Sample time in UTC ISO-8601, or `NOT_SYNCHRONIZED` before the sensor clock has the time |
| `channels[]` | Up to six **logical** channels, set up at install time |
| `channels[].type` | One of `PHASE_A_CONSUMPTION`, `PHASE_B_CONSUMPTION`, `PHASE_C_CONSUMPTION`, `NET`, `GENERATION`, `CONSUMPTION`, `SUBMETER` |
| `channels[].label` | Owner-set name, present only on `SUBMETER` channels |
| `eImp_Ws` / `eExp_Ws` | Cumulative imported and exported energy in **watt-seconds**. Divide by 3 600 000 for kWh |
| `p_W` | Real power in W (signed) |
| `q_VAR` | Reactive power in var (signed) |
| `v_V` | Voltage in V |
| `cts[]` | The four physical CT ports, `ct` 1–4 |
| `cts[].i_A` | Current in A. Only some firmware sends it |

### Gotchas

- **Pick channels by `type`, never by position.** Which channels exist, and in
  what order, depends on how the installer set up the sensor. Home Assistant
  templates that read `channels.3` broke on a three-phase install. Only the
  `cts` array has a fixed shape.
- **The spec declares no entities.** Every reading sits inside the `channels`
  or `cts` array, and an entity's state path is a dotted JSON path that
  cannot index into an array. A client that can select array entries should
  read CTs by their `ct` field and channels by `type`, using the field table
  above.
- **The field spellings in the vendor docs don't match real replies.** The
  docs print channel voltage as `V_V` and CT reactive power as `q_Var`. Replies
  owners posted use `v_V` and `q_VAR`. Read the observed spelling first and
  fall back to the documented one.
- **A missing field is not a zero.** If `i_A` is absent, leave the current
  unavailable. Deriving it from `p_W / v_V` ignores power factor.
- **Energy counters only go up.** If one drops, the counter was reset. It is
  not negative energy.
- **The sign convention for `p_W` isn't documented.** That matters on `NET`
  channels and on CTs installed backwards. Check it against a known load.
- **Poll at most once a second.** The sensor samples at 1 Hz. Home Assistant
  users polled at 1 s; the Hubitat driver defaults to about a minute.

## Initial setup

**An already-networked sensor needs no setup.** Find its address in the
router's DHCP lease list, reserve it, and read `/current-sample`. Nothing
advertises the sensor over mDNS or SSDP. An open port 80 is only a candidate
until a `/current-sample` reply checks out.

**A new or re-homed sensor** was set up through a withdrawn app, which only sent
plain HTTP requests to the sensor. On power-up,
if the sensor has no network it can join, it hosts its own Wi-Fi network. The
homeowner joined that network and entered the home network's details in the
app. These are the same requests, read from the vendor's installer app and **not
tried on a sensor**:

1. Join the sensor's Wi-Fi network. It answers at `192.168.4.1`.
2. Read `/index.html` and look for `Firmware Version`. Before 1.4.1, the vendor's
   advice is to open `http://192.168.4.1` in a browser and finish there.
3. Read `/scan_results.txt`: a heading line, then eight lines per network (id,
   name in hex, security value, security name, signal, channel, address, flag).
4. Request `/wifi_connect?as0=<name>&at0=<security value>&ap0=<passphrase>`, each
   part URL-encoded. The passphrase is sent unencrypted.

The buzzer reports each step:

| Sound | Meaning |
|---|---|
| 1 / 2 / 3 short beeps at start-up | One, two or three voltage connections detected |
| Falling tone at start-up | Voltage connection warning |
| Short chime | The sensor has started its own Wi-Fi network |
| Long chime (about a minute later) | The sensor joined the home Wi-Fi |
| Falling tone after setup | The join failed. The sensor starts its own network again |

We don't know the setup network's name. If you try these steps, please tell us
whether they worked.

## Checking and changing the wiring settings

`/basic-settings`, `/advanced-settings`, `/ct-config` and `/latest` show how the
sensor was told it is wired and what each CT port reads. `/settings.basic_save`
changes the first. Careful with `/ct-config`: with query parameters the same
address *changes* the CT types. `/chimes/play?chime=4` plays a sound.

## Pairing

There is none. The documented read is open to anything on the LAN.

One community driver reports a "Basic Authentication mode" on some units. In
that mode `/current-sample` answers 401 until it gets HTTP Basic credentials
set locally on the sensor (not the cloud login). A client should send no
`Authorization` header first, then retry once with credentials the owner
supplies, and only after a 401. Nobody has documented how the mode is turned on
or whether it has defaults.

## Factory reset and rebinding

- **Factory reset:** no procedure is documented in the manuals we reviewed, and
  none is guessed here.
- **New router:** the simplest fix is to give the new router the old SSID and
  passphrase on 2.4 GHz. The sensor then rejoins on its own. Otherwise the
  sensor falls back to hosting its own network after a failed join; follow the
  setup steps above.

## Out of scope

- The vendor cloud (`api.neur.io`, OAuth, history, appliances).
- The expansion port's Modbus interface. Its pinout and register map are not
  established.
- Firmware updates. They came from the cloud, and no local path is known.

## Integrations

- **Home Assistant:** a REST sensor on `/current-sample` with template sensors
  that select channels by `type`. The old core `neurio_energy` integration used
  the cloud and is dead.
- **Hubitat:** a community "Neurio" driver that polls the same endpoint.

## References

- [Neurio API documentation: Sensor Local Access](https://api-docs.neur.io/)
- [Neurio Sensor W1 User Guide (PDF, distributor-hosted)](https://www.itm.com/pdfs/cache/www.itm.com/w1-hem/manual/w1-hem-manual.pdf)
- [Neurio W1-HEM Installation Guide (PDF, distributor-hosted)](https://www.solaris-shop.com/content/W1-HEM%20Installation%20Guide.pdf)
- [jordanh/neurio-python](https://github.com/jordanh/neurio-python): token-free local read
- [Home Assistant community: local Neurio power sensor](https://community.home-assistant.io/t/support-for-local-neurio-power-sensor/69946)
- [Hubitat community: Neurio/PWRview driver](https://community.hubitat.com/t/project-neurio-pwrview-home-energy-monitor-driver/74453)
