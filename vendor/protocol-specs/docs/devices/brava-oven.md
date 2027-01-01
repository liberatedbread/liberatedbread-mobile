# Brava Oven

> **Status**: Research — cloud protocol documented from static app analysis; no app-visible local surface recovered
> **Protocol**: Wi-Fi (HTTPS REST + Socket.IO 1.x / Engine.IO 3 "DeviceNet" over WebSocket). The oven also uses Bluetooth, but only for its wireless temperature probe
> **Manufacturer**: Brava Home Inc. (acquired by Middleby Corporation, 2019)
> **Manufacturer Status**: Shutdown — ceased normal business operations effective 2026-03-06; cloud still answering as of 2026-08-18 and mostly on 2026-12-27, when `devicenet.brava.com` returned 503

## Overview

The Brava Oven is a countertop smart oven that cooks with six infrared
lamps ("Pure Light Cooking") across three zones, watched by an internal
camera, with a wired or wireless temperature probe and a colour touchscreen instead of
knobs. It is documented here because its maker is gone and its app-mediated
functions — account linking, app control, status, telemetry, camera and
cloud-delivered content — depend on Brava's cloud. The reviewed app exposes
**no local discovery or control surface**; that scoped finding does not
prove the oven has no undocumented LAN listener or other local interface.
Vendor documentation says ordinary on-oven use continues without Wi-Fi, but
exact offline recipe and current-cook coverage needs hardware verification.

The companion app does not talk directly to the oven in any recovered flow.
It uses "DeviceNet", a legacy Socket.IO bus at `devicenet.brava.com`, whose
message vocabulary and topic namespace are documented below. A replacement
service remains an experiment: oven token custody, actor binding and TLS
trust are still unknown.

## What works without Brava's cloud

| | Without the cloud |
|---|---|
| Manual cooking on the oven's touchscreen | Yes, according to Brava. Not tested by us |
| Recipes already on the oven | Probably, but which ones is not known |
| The app: starting cooks, status, camera, alerts | No. It only reaches the oven through Brava's servers |
| New recipes, linking an oven, updates | No |

There is no known way to control the oven from your own network or over Bluetooth. A
replacement for Brava's server might work, but nobody has checked whether the oven would
accept one. Even a cook sent from the app needs someone to press the button on the oven.

### Wireless temperature probe

Since the August 2023 update the oven pairs with Brava's wireless TempSensor over
Bluetooth, from the oven's touchscreen. The probe (PM891) belongs to the MeatStick PM890
family. An [open-source reader](https://github.com/jsittner/ha-themeatstick-ble) exists
for MeatStick probes, so reading Brava's directly may be possible. Nobody has tried it.

### Updates and recipes

The list of current software versions is public, but not where the oven downloads the software from, so there is no way to update
an oven by hand. Brava's recipe index can be downloaded without an account, but there is
no known way to load it into an oven. The spec has the addresses.

## Hardware

| Property | Value |
|----------|-------|
| Models | Brava Oven (original, metal door), Brava Glass (glass door); "Brava Pro" in 2024-era marketing |
| Radio | Wi-Fi 2.4 GHz DTS (2412–2462 MHz, ~40 mW) + 5 GHz UNII (5180–5825 MHz); **no Bluetooth** |
| FCC ID | [2AOGABRAVAONE](https://fccid.io/2AOGABRAVAONE) ("BRAVAONE", granted 2018-10-05) |
| On-device software | Linux; a `devicenetd` daemon speaks the cloud protocol, `coreui` runs the touchscreen UI |
| Sensors | Internal cook camera, wired TempSensor probe |
| Companion app | Android `com.brava` v1.20.8 (React Native + Hermes); no Bluetooth/location permissions — it cannot provision Wi-Fi |

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `device_ui` (Wi-Fi on the oven's touchscreen) + `cloud_account` (app sign-in + linking) |
| Setup AP / advertised name | None recovered in the reviewed app; no BLE provisioning path |
| Passphrase protection | not_applicable (typed into the oven itself; never crosses the app) |
| Confidence | medium (app side derived from static analysis; on-oven flow not replayed) |

Wi-Fi credentials are entered on the oven's own touchscreen — the app
manifest contains no Bluetooth, location, or SoftAP machinery, and no
provisioning code exists in the decompiled bundle. Mobile sign-in is
**email + password** to `POST https://api-94063.brava.com/auth/mobile/token`.
The returned `auth.token` is used unchanged for REST and DeviceNet. The
website's `POST /account/otp/` flow returns a separate `onetime_token` for
website auto-login; it does not issue the mobile DeviceNet credential.

Fresh oven linking is QR-assisted. The oven's `/appstore/` deep link carries
`operation=xlogin`, a transient `token=<xToken>` and `oven=<serial>`. After
the owner confirms the displayed serial, the app sends an empty JSON object
to `PUT /auth/mobile/xtoken?deny=false`, with the account bearer, xToken and
account actor ID in their respective headers. No certificate or private key
is exchanged by the app. On an `actors_linked` event it refreshes the whole
auth object with `GET /auth/mobile/token`, re-authenticates DeviceNet and
rebuilds its oven list from `auth.links`; the precise server-side transition
and oven-visible result remain unverified.

**Owner export**: preserve the complete raw mobile auth JSON, not just a
reconstructed five-field object. The app consumes `actorId`, `token`,
`expires`, `roles` and `links`, but that is not an exhaustive response
schema. The entire value is a sensitive bearer-credential and private
account/device-metadata export: encrypt it at rest, preserve unrecognised
fields, and never publish it. Ordinary Android backup is disabled for this
record; privileged owner-controlled extraction is required to read it.

**Factory reset**: Brava documents power-cycling first and, when necessary,
the on-oven **Erase Data and Settings** action. The erase clears preferences,
recent cooks and custom cooks and requires setting the oven up again. It has
not been run for this project; consult the archived vendor procedure rather
than experimenting on the only preserved installation.

**Rebinding to a new network**: in place, from the oven's touchscreen Wi-Fi
settings — the old network does not need to survive, and the app is not
involved. Re-linking to an *account*, however, is cloud-mediated and stops
working when the backend does.

## Protocol Summary

There is no BLE service table and no app-visible LAN endpoint table. The
recovered protocol is the cloud bus; this is not a hardware-wide negative
claim about every possible oven interface.

### DeviceNet (Socket.IO 1.x / Engine.IO 3, WebSocket-only)

The mobile app bundles Socket.IO client 1.7.2 and Engine.IO client 1.8.2,
uses **Engine.IO protocol 3**, and forces WebSocket-only transport. Its actual
endpoint is `wss://devicenet.brava.com/devicenet/` with `EIO=3`,
`transport=websocket` and a generated `sessionid` query value. The path is a
replacement for the library default, not a prefix followed by `socket.io`.
An EIO4-only modern server is not a drop-in substitute.

An earlier, **separate** live probe on 2026-08-18 found this endpoint:

```
GET /devicenet/socket.io/?EIO=4&transport=polling
→ 0{"sid":"...","upgrades":["websocket"],"pingInterval":25000,"pingTimeout":5000}
```

That observation establishes only that another server route answered EIO4
polling. It is not the app's wire version, transport or path.

Application session: connect → `HI` (the mobile profile advertises `ACK`
support) → `BRAVA-TOKEN` with `{"tokens":["<auth.token>"]}`. The token is
unchanged. Only an auth response with `code == 200` makes the wrapper ready.
`SUB` / `UNSUB`, `PUB`, `TRACK`, `ACK` and `ERR` complete the recovered
vocabulary. Published messages carry `{id, sentAt, sequence,
sentAtDeviceEpoch}`. An `ACK` carries `{code, topic, requestId}` and matches
a publish when `requestId == id`; the default wait is 20 seconds.

**Actor identity and topics**: the account actor comes from `auth.actorId`.
Oven actors are separate entries in `auth.links` matching
`oven:[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}`. How the oven authenticates as
that actor is unknown. `<aid>` below is the raw actor appropriate to each
topic; `<env>` is production / qa / local.

The app normalizes the **whole concatenated topic**, in order: remove every
`:`, replace every `-` with `_`, then lowercase the complete result. For
example, the invented raw topic `status.request.oven:ABCD-EFGH-IJKL` becomes
`status.request.ovenabcd_efgh_ijkl`. Do not normalize only the actor segment.

| Topic before normalization | Direction | Use |
|-------|-----------|-----|
| `status.request.<aid>` | app → oven | Request full status |
| `telemetry.request.<aid>` | app → oven | Request telemetry stream |
| `telemetry.data.<mode>.<rate>.<aid>` | oven → app | Telemetry (`full` / `oncepersecond` seen) |
| `camera.request.<aid>` | app → oven | Request camera feed (chunked or framed) |
| `camera.data.<aid>` | oven → app | Camera frame chunks (reassembled via `frameNumber`/`chunks`) |
| `remotecontrol.<aid>` | app → oven | **All control commands — documentary only** |
| `<env>.event.oven.devicenetd.cook_started.<aid>` | event | Cook started |
| `<env>.event.oven.devicenetd.cook_completed.<aid>` | event | Cook completed |
| `<env>.event.oven.devicenetd.error_occurred.<aid>` | event | Oven error |
| `<env>.event.oven.coreui.cook_almost_complete.<aid>` | event | UI-level cook-nearly-done |
| `<env>.event.backend.auth.actors_linked.<aid>` / `..._unlinked` | event | Account-scoped link events |
| `<env>.event.backend.prefs.preference_updated.<aid>` | event | Prefs sync |
| `<env>.event.cms.publisher.custom_cook_updated.<aid>` | event | Content sync |

**Status, telemetry and camera** (from the app; no oven message has been seen):

- **Status**: publish the topic alone. The reply names the current recipe and the
  oven's software versions. The app shows the oven as offline if nothing arrives
  within 20 seconds.
- **Telemetry**: ask with `mode: "full"` and `rate: "oncepersecond"`. The app reads the
  cook state, system mode, probe temperature and cook timer. The temperature unit is unknown.
- **Camera**: ask with `transferMode: "chunked"`. Acknowledge every message, group the
  parts by `frameNumber`, sort them by `chunk` and join them. The app shows the result as a JPEG.
  It repeats the request every 60 seconds, which is not the frame rate.

The spec lists the field names.

**Control safety boundary**: all actuation details are documentary,
**advanced, attended and `generic_binding: false`**; the spec declares no
executable oven controls. Do not expose `remotecontrol` publishes as generic
buttons, switches, automations or discovery-time writes. Recovered actions
are `start`, `stop`, `pause`, `step`, `reset`, `acknowledgeStatus`, `enqueue`
and `none`. A listed action does not show that an oven accepts it remotely. The
app's "all ovens" option sends one message to each linked oven that is connected
and not already active. App-sent cooks require a person at the oven to press its
**physical start button** before heating. A replacement must preserve that
interlock, and an ACK is not proof of heating. Begin any replacement work
with read-only status and telemetry.

### REST API (supporting services)

The mobile auth base is `https://api-94063.brava.com/auth/mobile`, with
`POST /token` for email/password sign-in, `GET /token` for validation/refresh,
and `PUT /xtoken?deny=false` for QR approval. Website OTP and auto-login use
`/account/otp/` and `/account/auto_login/` on the separate website/shop base.

Other services include recipes (`/recipes/`, `/recipev3/`, `/publisher`),
custom cooks (`/custom_cooks/`, `/v2/custom_cook/`, `/v3/custom_cook/`),
cook history and metrics (`/cooking/cooklog[s]/`, `/cooking/metrics/`), push
registration (`/notifier/api/link_device/` — not oven linking), preferences
on `prefs.brava.com`, and timelapse videos of past cooks on AWS API Gateway
(`cookvideo-prod`, us-east-2). The timelapse address is separate from the live
camera, and nobody has requested it for this project.

### Scope of the no-local-surface finding

The reviewed app contains no mDNS advertisement, SoftAP provisioning flow or
direct HTTP-to-oven client. The oven's Bluetooth is only
known to be used for the wireless probe. The 2018 FCC grant lists Wi-Fi only, but it
predates that probe. These facts establish no **app-visible** local surface;
they do not establish that no undocumented oven-side listener exists.

## Cloud Dependency & Home Assistant Guidance

No Home Assistant, ESPHome or other open-source Brava integration was found.
A cached bearer alone is not a complete local integration: the oven's TLS
trust, oven token/actor binding and DeviceNet behavior must also be
established.

Cloud loss removes fresh app sign-in and linking, cloud-delivered content and
updates, and DeviceNet-mediated status, telemetry, camera and remote enqueue.
Cached content does not create an offline DeviceNet mode. Vendor
documentation says the oven works without Wi-Fi for ordinary on-device use;
which recipes and active/queued cooks survive requires hardware testing.

**Preservation comes before server construction.** Export and encrypt the
complete mobile auth JSON and owner content, then passively capture an
already-linked oven's DeviceNet boot/auth, QR-link exchange and TLS metadata
while the original service remains available. Do not publish tokens, xTokens,
session links or device-identifying values.

A replacement must satisfy three independent gates: the oven accepts its TLS
certificate; the oven's credential can be mapped to the expected oven actor
with any additional checks understood; and the service reproduces legacy
EIO3, `HI`/`BRAVA-TOKEN`, ACKs, normalized topics and the link roster. Test
with synthetic mobile credentials first, then read-only oven exchanges. Do
not start a cook to test connectivity. Firmware-update capture and
hardware/firmware examination are separate follow-up tasks.

## Tools Used

- [x] jadx (native shell + manifest)
- [x] hbc-file-parser / hbc-decompiler (Hermes v94 bundle → pseudo-JS)
- [x] Live HTTPS probes of the vendor cloud (2026-08-18 and 2026-12-27)
- [x] Public recipe index, version list and service status (2026-12-27)
- [x] Focused offline auth/transport/topic re-review (2026-11-30; no new requests)
- [ ] Hardware capture of DeviceNet traffic (requires a linked oven)
- [ ] DNS-redirect TLS-pinning probe against the oven
- [ ] Firmware-update traffic capture / eMMC dump

## References

- [FCC filing 2AOGABRAVAONE](https://fccid.io/2AOGABRAVAONE) — 2018, lists Wi-Fi only; older than the wireless probe
- [Brava support / shutdown notice](https://support.brava.com/) — operations ceased 2026-03-06; services may be discontinued at any time
- Machine-readable spec: `device-specs/devices/brava-oven.yaml` (sources: `com.brava` v1.20.8, sha256 `884e566f…b6216`, APKPure CDN, 2026-08)

## Contributors

- @opengreeniot — app acquisition, decompilation, DeviceNet protocol recovery, live cloud probes
