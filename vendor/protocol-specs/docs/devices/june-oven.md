# June Intelligent Oven

> **Status**: Research (stock firmware)
> **Protocol**: Wi-Fi → vendor cloud only (REST + WebSocket); no stock LAN or BLE control surface
> **Manufacturer**: June Life, Inc. (acquired by Weber-Stephen Products, 2021)
> **Manufacturer Status**: Shutdown — **all cloud services retire 2026-09-22**

## Overview

The June is a countertop convection oven with a 5-inch touchscreen, an interior
camera and a probe thermometer. On **stock
firmware**, every connected function — remote control, camera, guided cooks,
recipes — is relayed through June's cloud. No usable stock local API, AP-mode
provisioning or BLE control surface is known, and no mDNS/SSDP advertisement has
been observed.

!!! info "Project July is separate replacement firmware"
    A second-generation Tegra/APX oven converted with **Project July installer
    0.9.1** has native local pairing, cook control, status and camera APIs. See
    [June Oven — Project July](june-oven-project-july.md). That conversion does
    not reveal a local API on stock firmware and does not make Gen 1 or Gen 3
    compatible.

!!! warning "Hard shutdown: 2026-09-22"
    Weber retires the June app and **all** cloud services on **2026-09-22**
    ([Weber's FAQ](https://consumer-care.weber.com/s/article/What-is-happening-to-the-June-App)).
    After that date: remote control, live camera, recipes, push notifications,
    pairing of new companions, and all software updates stop working. The oven
    keeps cooking from its own touchscreen, and on-device food recognition
    survives frozen at its last model.

    **Do not factory-reset the oven.** June's documentation said first boot
    needs Wi-Fi and a software download. Firmware builds flagged OTA-only cannot
    pass setup without an applied update. The Gen 2 images we examined
    (1.24.1.36 and 1.20.0) lack that flag, but the rest of their setup is
    untraced, so what a reset does after the shutdown is unknown.

    **Pairing ended with the cloud.** The PIN and the SRP exchange both ran
    through June's servers, so since 2026-09-22 no new companion can be
    paired. The oven still trusts an Ed25519 seed paired before then, and it
    cannot be minted again, so keep it. It does not restore remote control by
    itself: the stock oven pins June's certificate keys and rejects any
    replacement server.

The full stock wire protocol has nonetheless been recovered (see References),
so this page documents both the dependency and the protocol. Certificate pinning
in the oven rules out a replacement cloud reached by DNS redirect alone. For a
supported second-gen oven, Project July is a replacement-firmware local path.

## Hardware

| Property | Value |
|----------|-------|
| Models | Gen 1 (JCP01, 2016), Gen 2 (codename "meerkat"), Gen 3 (JCH03, 2020) |
| Chipset | Gen 1/2: NVIDIA Tegra K1, 2 GB RAM, 8 GB flash. Gen 3: MediaTek MT8385, 2 GB LPDDR4, 16 GB eMMC |
| Radio | Wi-Fi. BLE hardware present on Gen 1 and Gen 3 but **unused by any known firmware** |
| Firmware | "juneOS", AOSP-derived; latest build known to us 1.24.1.36 (built 2022-09-15); a former June engineer said he preserved 1.24.1.34 |
| FCC ID | Grantee 2AJGA ([fccid.io/2AJGA](https://fccid.io/2AJGA)) |

The companion app's decompiled source contains zero BLE GATT service UUIDs, and
Weber's FAQ states Bluetooth is not supported. A former June/Weber engineer
described BLE local control as R&D that was deprioritized when the line was
discontinued in 2023. **Assume no BLE surface exists** — the one cheap open
experiment is to BLE-scan a powered oven and publish the result, whichever way
it falls. ADB and terminal access are removed from the shipped user-mode
firmware.

## Initial Setup

| Property | Value |
|----------|-------|
| Setup required | Yes |
| Method | `device_ui` (Wi-Fi entered on the oven's touchscreen) + `cloud_account` (PIN pairing) |
| Setup AP / advertised name | None — there is no SoftAP, BLE or WPS provisioning path |
| Passphrase protection | not_applicable (credentials never leave the touchscreen) |
| Confidence | high (documented in a clean-room spec executed against a real oven; not replayed by us) |

Pairing a companion runs through the cloud:

1. The client registers itself: `POST /2/devices/register` with a random
   `device_id`, a random 32-hex password, and the app's published protocol
   constants → 7-day Bearer token.
2. The client requests a pairing code. The cloud returns **five** digits; the
   client appends two random digits and a Damm check digit, displays all eight,
   and the user types them on the oven. The five-digit code is the `{code}` in
   the route below.
3. The client acts as the **SRP-6a server** (roles are inverted; the oven is
   the client): RFC 5054 8192-bit group, g=19, SHA-1, identity `"user"`,
   password = all eight displayed digits. It waits for the first `10026` frame,
   which carries the oven's public value `A`, then POSTs
   `{key_info: {salt, B, companion_info}}` to
   `/2/devices/pairing/{code}/companion`, where `companion_info` is sealed with
   a NaCl secretbox under `K = BLAKE2b-256(S)`.
4. **Do not DELETE the pairing session early** — the oven has not finished SRP
   yet and will emit `10027 PairingSessionInvalidated`. Wait for the second
   `10026` frame carrying `oven_info`.
5. `GET /2/devices/{deviceId}/associated` returns the `oven_id`.

Persist — and export — `oven_id`, `device_id`, the device password and the
Ed25519 seed. All of it becomes un-mintable on 2026-09-22.

**Factory reset**: Settings > Maintenance > Factory Reset > Erase Oven. Per
June's own article it erases network connections, paired devices, cook history,
adjusted cook programs and log files, and cannot be undone. Do not use it on a
stock oven: nobody has reported whether setup can be finished without June's
servers.

**Unpairing**: remove the companion on the oven's Connect screen. In the
protocol, message `11012` with `companion_id` makes the oven delete that
companion, and the oven accepts it unsigned. On each socket connect the oven also
fetches its associated-companion list and deletes any companion missing from it.

**Rebinding to a new network**: in place, from the touchscreen — no reset and
no cloud involvement needed for the network join itself.

## Protocol Summary

Cloud REST + a signed JSON-over-WebSocket command channel. On stock firmware
there are no known BLE services or local HTTP endpoints. July's local routes
are documented separately, not added to this stock surface.

### Hosts

| Role | Production |
|------|-----------|
| REST | `https://api.junelife.com` (`/2/…`) |
| Messaging REST + WebSocket | `https://messaging.junelife.com`, `wss://messaging.junelife.com/1/messaging/websocket/companion` |
| Recipes | `https://recipes.junelife.com` (never captured) |
| OTA | `https://june-us-prod-devices-ota.junelife.com` (named in the oven firmware). The Weber app's SDK names `devices-ota.walker-cloud.com` and `dev-devices-ota.junelife.com`; no oven is known to use them |

Each junelife host has a `dev-` staging twin. All hosts answered TLS/HTTP when
probed 2026-08-18, and the TLS wildcard was renewed to 2027-01-31 — the only
cliff is the announced shutdown.

### Frame format

Compact JSON with **exact key order**: `v, message_code, order, time,
signature, device_name, device_id, data, target`. The signature is 72 bytes —
`base64(BLAKE2b(pubkey, 8) ‖ Ed25519_sign(canonical_json))`, computed with the
signature field empty. **A wrong signature is silently dropped**: no ack, no
error, so clients must bound the wait with a timeout. Five codes are exempt from
the check: `11012`, `11025`, `11027`, `11030` and `12001`. Temperatures are integer
milli-degrees Celsius (350 °F = `176667`); durations are milliseconds.

### Message codes (selected)

| Dir | Code | Meaning |
|-----|------|---------|
| → | 11002 | Preheat / start cook (`primitive_type`, `temperature_cavity` in milli-°C); air fry is `airfry` |
| → | 11004 | Cancel cooking with the **actual reported** `plan_id`, not a hard-coded zero |
| → | 11005 | Set cavity target in place first, with the actual `plan_id`; only an explicit refusal can authorize the restricted restart path |
| → | 11006 | Set timer (ms) with the actual `plan_id` |
| → | 11011 | Ping / keepalive (~7 s) |
| ← | 10012 | Cook notification; `NOTIFICATION_PREHEAT_COMPLETE` is deduplicated per cook session against the plan's preheat-hold transition |
| ← | 10015 / 10016 | Plan update / temperature-step change; a stale 10015 cannot regress a later 10016 step |
| ← | 10020 | Ack — `success` / `not-allowed` / `door-open` / `not-ready` / `cleaning` |
| ← | 10018 | Device state — `idle` / `active` |
| ← | 10013 | Telemetry ~1 Hz — cavity temp, probe array, optional weight, progress |
| ← | 10011 | Camera frame — ~1 fps JPEG stills via short-lived signed URLs, never video |
| ← | 10026 / 10027 | Pairing info / pairing session invalidated |

The full code table (including guided-cook and recipe codes) is in
`device-specs/devices/june-oven.yaml`. The `10020` ack vocabulary is the
protocol's own safety channel — surface it verbatim, never collapse it into
"failed". A start acknowledgement can precede the new plan report: wait for
that report before Stop, timer or temperature commands, and ignore late frames
from the replaced plan. After a refused 11005, restart only a phone-startable,
restart-eligible plan-0 cook; never restart fixed-plan, grill or
touchscreen-originated programs. A timeout is not a refusal and never
authorizes cancellation. June's remote-preheat disable and 30-minute no-food
auto-off (added after 2019 self-preheating incidents) live on the oven; no
client should offer a way around them.

### Conformance without hardware

`mvanhorn/printing-press-library` ships byte-exact synthetic vectors for the
signature, SRP-6a, the Damm check digit and the secretbox seal
(`internal/june/testdata/vectors.json`). An implementation that agrees with
those vectors byte-for-byte is wire-compatible — no oven and no network needed.

## Cloud dependency and Home Assistant keep-alive

Existing integrations (`keithah/homebridge-june-oven` and the HA integrations
built on it) are **cloud clients**: they talk to June's servers, not to the
oven. When the servers shut down on 2026-09-22 they stop working — the plugin
author's own words are that it "is toast" then.

Practical guidance for HA users:

- **Before 2026-09-22**: pair while pairing still works and **export your
  pairing material** (`oven_id`, `device_id`, device password, Ed25519 seed).
  Do not factory-reset the oven.
- **After 2026-09-22**: the stock oven remains a perfectly good touchscreen
  oven. DNS-redirecting the junelife hosts to a **replacement cloud** does not
  work on stock firmware: the oven (read from the Gen 2 1.24.1.36 image) accepts
  only a trusted chain containing June's own certificate key or the GoDaddy
  intermediate or root key, on both REST and WebSocket. Its clock also starts at the
  firmware build date (2022-09-15) until corrected, apparently from public time
  servers, so a server certificate would have to be valid then too. For a
  supported second-gen Tegra/APX unit, the separate
  [Project July](june-oven-project-july.md) installer and maintained local
  clients are the alternative.
- TCP **8156** is not a control path. One owner saw it open for under a second
  at boot, and static analysis ties it to a key-check service with no control
  function.

## Tools Used

- [x] jadx — decompile of `com.junelife.companion` 1.24.1.11 (final) and `com.weber.connect`
- [x] Live host probes (DNS/TLS/HTTP) of all junelife and OTA hosts, 2026-08-18
- [x] Static analysis of a Gen 2 (`meerkat`) firmware dump, 1.24.1.36 and 1.20.0
- [ ] BLE scan of a powered oven; mDNS browse for `_june-oven._tcp` (the firmware
      contains code that registers it, never seen on air)

## References

- [keithah/homebridge-june-oven](https://github.com/keithah/homebridge-june-oven) — clean-room protocol spec + working clients, verified against a real `meerkat` oven
- [mvanhorn/printing-press-library](https://github.com/mvanhorn/printing-press-library) — byte-exact conformance vectors (the test oracle)
- [Weber FAQ — June app shutdown](https://consumer-care.weber.com/s/article/What-is-happening-to-the-June-App)
- [FCC grantee 2AJGA](https://fccid.io/2AJGA)
- [Owner thread: reset ovens brick after 2026-09-22](https://www.reddit.com/r/Juneoven/comments/1v75wr7/new_and_reset_ovens_will_be_bricks_after_922/)

## Contributors

- Liberated Bread research — re-acquisition, hashing and jadx spot-verification
  of the final companion app (2026-08-18); OTA service recovery from the sibling
  Weber app; live host probes
- keithah — clean-room protocol spec and reference implementation (third-party,
  hardware-verified)
- mvanhorn — synthetic conformance vectors
