# devolo Home Control

> **Status**: Spec Available (from public sources; not replayed against hardware)
> **Protocol**: Z-Wave Plus EU (868.4 MHz), manufacturer ID `0x0175` (the two thermostats may report Danfoss `0x0002`)
> **Manufacturer**: devolo AG (Aachen, Germany)
> **Manufacturer Status**: Shutdown — Home Control cloud switched off 2025-12-31

## Overview

devolo Home Control was a German-market Z-Wave smart-home system (launched
2015): a Z-Wave-to-IP gateway (the MT2600 "Zentrale") plus ~15 device SKUs,
all of them rebadged standard Z-Wave Plus devices. devolo announced the end
in a [press release dated 2025-08-21](https://www.devolo.de/de/ueber-devolo/presse/2025/abschaltung-der-home-control-server):
the Home Control servers shut down on **2025-12-31**, and they did.

This is the cleanest possible rescue case: **every device except the hub is a
standard Z-Wave slave** and works with any third-party Z-Wave controller.
No firmware work, no exploits — exclude, re-include, rebuild automations.

## What died, what still works

| Function | State after 2025-12-31 |
|---|---|
| Vendor app + web portal | Dead; app delisted from the stores |
| Remote access, voice control, notifications | Dead |
| Reconfiguration (rules, scenes, schedules, adding devices) | Fresh app onboarding is dead; local gateway management can continue with already-cached UUID + local passkey. Fresh credential acquisition depends on mydevolo |
| Pre-programmed schedules and if/then rules | **Still execute locally** on the MT2600 ("autopilot"), until something needs changing |
| mydevolo account backend | **Still running** (no announced shutdown date, "no guarantee" per Home Assistant) |
| Home Assistant `devolo_home_control` integration | Alive as a stopgap: local API on the gateway (mprm REST/WebSocket). Fresh credentials come from mydevolo; already-cached credentials can keep local access working without it |

The official successor is **ROCKETHOME**: a paid migration service that moves
the hub into its own subscription cloud — **99 €/year plus ~30 € one-time
activation** ([rockethome.de/devolo-landingpage](https://rockethome.de/devolo-landingpage)).
Rules and scenes are not migrated and the supported-device whitelist has
gaps. Home Assistant's [shutdown alert](https://alerts.home-assistant.io/alerts/devolo_home_control/)
notes the ROCKETHOME service is not compatible with the HA integration and
recommends **manual migration to Z-Wave JS** instead.

## The app

`com.devolo.homecontrol` — delisted from the store fronts at the shutdown,
but the APK still downloads via the Play API by package id (checked
2026-08-04 with apkeep; sha256 starts `d6115cd03e19ae69`). Static inspection
shows REST + WebSocket clients against `homecontrol.mydevolo.com` and
`*.devolo.net`, **plus a real LAN path**. Its cached account UUID and
per-gateway local passkey can establish local management without contacting
the cloud. Fresh acquisition of those credentials still depends on mydevolo.
The local API is also documented by
[devolo_home_control_api](https://github.com/2Fake/devolo_home_control_api),
the library behind the HA integration. These are reported client findings,
not a hardware-replayed session.

## Cached-credential local gateway session

Pin the intended MT2600 by an owner-known address associated with the exported
`gateway_id`. Do not accept the first discovery or portal response: the stock
app tries its cached pair against discovered hosts and accepts the first
usable link without verifying the gateway ID.

Discovery evidence differs by client generation. The reviewed Android app
queries `_http._tcp.` (canonical `_http._tcp.local.`) services whose names
start `Home Control`, ignores the advertised port and uses **HTTP port 80**.
The independent Python client uses
`_dvl-deviceapi._tcp.local.`. Do not silently treat those advertisements as
interchangeable or as proof of gateway identity; firmware routing and ID
association remain open.

With the pinned gateway and exported pair, the bounded local sequence is:

1. `GET http://<pinned-gateway>:80/dhlp/portal/full` with HTTP Basic
   `base64(UTF-8(account_uuid + ":" + local_passkey))`. Require a 2xx response
   and a JSON `link`. Requiring 2xx is deliberately stricter than the stock
   app, which parses a link without first checking status. A 503 means the
   gateway has rebooted and is not fully started yet.
2. Treat the link as session material. GET it with a persistent cookie jar,
   retaining cookies through redirects and requiring final 2xx. For this
   bounded client, reject a link or redirect that changes authority away from
   the pinned gateway.
3. Reduce the final link to `scheme://host:port/` and use that as the mPRM
   base. POST JSON-RPC 2.0 to `remote/json-rpc`; events use
   `/remote/events/` (a WebSocket) on the same cookie-retaining session. The
   spec lists the methods, topics and message keys.
4. On session expiry, repeat the portal/link/cookie sequence with the Basic
   pair. Expiry can arrive as HTTP 200 with JSON-RPC `error.code` 401 in the
   body. Cookies and portal links are not durable owner exports.

A safe first verification is read-only `FIM/getItemsMetadata`. The initial
channel is plaintext HTTP, so use only a trusted owner LAN and protect logs.
This spec declares no pairing, reset, unregister or credential-write
operation through the local session.

### Export before logout or cache loss

An **independent local client** needs only, per gateway:

- `gateway_id` — outer key of the app's per-gateway cache, used to select the right pair;
- `account_uuid` — inner `uuid`, the Basic username;
- `local_passkey` — inner `passkey`, the Basic password.

Preserve an export timestamp and owner mapping/role/firmware context when
available. Do not assume a passkey length or character set. Treat the pair as
a reusable bearer credential until revoked, reset or rotated, not as a proven
perpetual key.

A **stock-app restore** is different: preserve the app's complete default
preferences file, including the whole per-gateway cache with each entry's
nested gateway record and gateway address, the matching selected-gateway id,
the stored user id, login state, the remember-login flag set to true, account
metadata and the app's encrypted password blob. A pair-only export can make
the stock local login fail while reconstructing its gateway list. The
manifest permits backup, but actual adb/OEM backup and restore are unverified.

Export before logout, disabling remember-login or account cleanup, all of
which can erase cached credentials. A successful empty or invalid cloud
gateway-list refresh can also replace the map, and a missing or malformed
stored user id deletes it. The nested gateway object
duplicates the passkey, and the full preferences contain account/session and
personal data: encrypt the entire export and never publish it. Portal cookies
are conveniences, not a substitute for this backup.

No local mint or rotation path was recovered **in the shipped client**.
Gateway-served portal resources, dynamic mPRM metadata and firmware were not
audited, so this is not a universal claim that no such endpoint can exist.
Fresh acquisition remains cloud-dependent; a factory serial, label Security
ID or Z-Wave node ID is not a substitute for the Basic pair.

### Stock-app recovery traps

The stock app does not fall back for every cloud failure. An HTTP error from
the initial cloud UUID request — including 401, 403, 500 or 503 — returns a
login failure without trying local recovery. Non-HTTP DNS, TCP, TLS or parse
failures can reach the cached-credential LAN path. An independent client can
avoid this distinction by starting directly with the pinned local session.

Cold stock login also has an approximately **1.5-second** first-attempt
budget covering discovery, service resolution and the portal round trip. A
timeout maps to no-connection and the later untimed attempt is discarded, so
valid restored state can fail intermittently on a slow LAN.

Once a cloud session is running, HTTP status errors never make the app switch
to the LAN. TLS failures do not either while the cloud host is still reachable.

## SKU → OEM mapping

The devices report Z-Wave manufacturer ID **`0x0175`** (373, "devolo Home
Control" — see OpenZWave's
[manufacturer_specific.xml](https://github.com/OpenZWave/open-zwave/blob/master/config/manufacturer_specific.xml)).
The two Danfoss-made thermostats are the exception: they may report Danfoss
`0x0002` instead.
The OEM identities below come from the
[openHAB/OpenSmartHouse Z-Wave device database](https://github.com/openhab/org.openhab.binding.zwave/tree/main/doc/devolo),
which files several devolo devices under their OEM thing-types. Confidence
is `reported` throughout — transcribed, not lab-verified.

| devolo SKU | Device | OEM identity |
|---|---|---|
| MT02600 | Zentrale (gateway) | devolo own design — **the only e-waste item** |
| MT02646 | Smart Metering Plug (1st gen) | Philio PAN11 |
| MT02792 | Smart Metering Plug (2nd gen) | Philio PAN11 family |
| MT02647 | Motion Sensor | Philio PST02-1B (motion + temp + lux) |
| MT02648 | Door/Window Contact | Philio PST02 family (contact variant) |
| MT02651 (database name 09813) | Smoke Detector | unverified (Philio-style command classes) |
| MT02755 | Humidity Sensor (temp + humidity) | unverified (Philio-style) |
| MT02756 | Water/Flood Sensor | unverified (Philio-style) |
| MT02758 | Siren | unverified |
| MT02652 | Wall Switch (2 rockers, battery) | Z-Wave.me wall-controller family (also POPP) |
| MT02653 | Key Fob (4 buttons) | Z-Wave.me KFOB (manual text is the KFOB's verbatim) |
| MT02759 | Flush-Mount Switch (in-wall relay) | Qubino-derived flush module |
| MT02761 | Shutter Control (in-wall) | Qubino-derived (Flush Shutter family) |
| MT02760 | Flush-Mount Dimmer | Qubino-derived (Flush Dimmer family) |
| MT02650 (art. 09356) | Radiator Thermostat | **Danfoss** — filed under manufacturer Danfoss in the database; LC-13 family |
| — (UK order no. 09507) | Room Thermostat | **Danfoss** RS room sensor (014G0159) |

## Migration cheat-sheet

The universal pattern: put the **new** controller into *exclusion* mode and
run the device-side exclusion procedure — this works even though the old
network is dead, because exclusion is initiated on the device. Then include
normally. Keep battery devices awake during the interview or it stalls.

| Device | Exclude | Include | Factory reset / notes |
|---|---|---|---|
| Metering Plug MT02646 | Front button 3× in 2 s | same | — |
| Metering Plug MT02792 | ON/OFF button 3× in 1.2 s | auto-inclusion ~2 min after power-up, or 3× in 1.2 s | Hold ON/OFF ≥ 10 s |
| Motion MT02647 / Contact MT02648 | Tamper key 3× in 1.5 s | same | Tamper key 4×, hold 4th until LED off (~3 s), release within 2 s |
| Smoke Detector MT02651 | Program switch ≥ 1 s, or a short press of the front test-alarm button | same | Exclusion is the factory reset. The fiddly one: battery out/in, seat in mount, then press the transparent button; success = yellow LED + beep. Expect retries ([community thread](https://community.home-assistant.io/t/how-to-include-devolo-smoke-detectors/668418)) |
| Humidity MT02755 | Tamper key 3× in 1.5 s | first power-on does Network Wide Inclusion | — |
| Flood MT02756 | Tamper key 3× in 1.5 s | same | — |
| Siren MT02758 | Not documented | Not documented | Alarm off as shipped; a 3-minute removal alarm turns on once it joins a network |
| Wall Switch MT02652 | Any button 1 s | same | — |
| Key Fob MT02653 | Management mode: button 3, then short press 3 | Fresh: hold button 1 for 1 s | Management mode: button 3, then hold button 4 ~5 s. Re-do associations on the new network |
| Flush Switch MT02759 | Toggle I1 3× in 5 s (params kept) | auto ~2 min after power-up, or I1 3× in 5 s | I1 5× in 5 s within 60 s of power-up. Service button S only on 24 V SELV |
| Shutter MT02761 | Toggle I1 3× in 3 s | same | Re-run position calibration after migrating |
| Flush Dimmer MT02760 | I1 3× in 3 s | auto ~2 min, or I1 3× in 3 s | **Never use the S button on 110–230 V mains** |
| Radiator Thermostat MT02650 | Short press middle button | same | Briefly remove one battery, reinsert it holding the middle button until all symbols show. That leaves it in mounting mode, where it cannot be included: with it on the valve, press the middle button 3 s first. Check your new controller can set the temperature offset (Climate Control Schedule CC) before migrating |
| Room Thermostat | Hold up + down + LED buttons 5 s | Short press of the LED button | Briefly remove one battery, reinsert it holding the LED button until the red LED lights |

Smoke detector caution: a Basic Set or Binary Switch command of `0x00` stops
the MT02651 sending smoke alarms to the controller; `0xFF` turns them back on.
Its radio report is not a certified alarm path either way.

## Target hardware

- **Home Assistant Green + Z-Wave stick** (e.g. Connect ZWA-2) with Z-Wave
  JS — the migration path HA itself recommends; reported ~120–180 € total.
- **Homey Pro** (~399 €) — caveat: devolo-badged Philio devices report
  manufacturer ID `0x0175`, which current Philio Homey drivers don't match,
  so they [pair as "Unknown Z-Wave Device"](https://community.homey.app/t/philio-app-devolo-badged-philio-devices-pair-as-unknown-z-wave-device/148412);
  siren/flood drivers are open community requests.
- openHAB, homee, Hubitat, Z-Wave.me — all work; the openHAB database
  already contains full channel/parameter definitions for most SKUs above.

Automations are **rebuilt from scratch** on the new system — only
ROCKETHOME migrates any configuration at all, and only partially.

## Hub disposal

Fresh stock MT2600 onboarding requires cloud-issued credentials, and no local
mint/rotation path was recovered in the shipped client. A client with an
exported UUID/passkey pair can keep managing the gateway locally without
mydevolo; without that pair, the choices are the ROCKETHOME subscription
migration, the mydevolo-dependent stopgap, or replacement. Everything else in
the estate should be migrated, not discarded — the used market is flooded
(hubs ~10 €, thermostats 5–22 €), which also makes these devices cheap Z-Wave
spares for anyone already on Z-Wave JS.

## References

- [devolo press release (2025-08-21)](https://www.devolo.de/de/ueber-devolo/presse/2025/abschaltung-der-home-control-server)
- [Home Assistant alert: devolo Home Control server shutdown](https://alerts.home-assistant.io/alerts/devolo_home_control/)
- [Home Assistant devolo_home_control integration](https://www.home-assistant.io/integrations/devolo_home_control/)
- [openHAB Z-Wave DB — devolo device set](https://github.com/openhab/org.openhab.binding.zwave/tree/main/doc/devolo)
- [OpenZWave manufacturer_specific.xml — 0x0175](https://github.com/OpenZWave/open-zwave/blob/master/config/manufacturer_specific.xml)
- [ROCKETHOME devolo migration offer](https://rockethome.de/devolo-landingpage)
- [devolo_home_control_api (local gateway API)](https://github.com/2Fake/devolo_home_control_api)

Machine-readable spec: `device-specs/devices/devolo-home-control.yaml`
