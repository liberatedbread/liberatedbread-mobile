<!-- Copyright 2026 Pigs Can Fly Labs LLC
     SPDX-License-Identifier: Apache-2.0 -->

# What to take from the other open-source home apps

Status: **plan, nothing executed**. Written 2026-12-25 against `f6805b1`,
from reading the other apps' source, not from running them. File and line
references here will age quickly; re-check them before starting a phase.

"HA apps" is read as the two official Home Assistant companion apps first,
then the open-source apps closest to what we do. The aim is not to become a
Home Assistant client. It is to take what they learned about *keeping devices
reachable, reported and quick to control*, and apply it to every device in the
catalogue, Bluetooth included.

## The short version

1. **Fix the Home Assistant forwarder first.** It can report success while
   Home Assistant discards everything (§2). Small, and clear of today's PRs.
2. **Move readings out of the widget.** A reading reaches Home Assistant only
   while the widget that shows it is on screen, and only over BLE. Nearly
   everything else here needs one stream of readings, whatever the transport.
3. **Decode advertisements generically.** The largest Bluetooth gain: live
   sensors with no connection, no pairing and little battery.
4. **One "quick action" layer**, then thin native surfaces on it: Shortcuts,
   Siri, Android Device Controls, widgets, NFC.
5. **Give devices their own identity in Home Assistant**, through MQTT
   discovery or our own integration. The API we use now cannot do it.
6. **Do not build a Bluetooth proxy yet.** Home Assistant is proposing its own
   protocol for phones; wait for it.

## 1. Who we looked at, and what we may copy

| App | Commit read | Licence | Worth learning |
|---|---|---|---|
| [HA Android](https://github.com/home-assistant/android) | `e6229d1`, 2026-12-24 | Apache-2.0 | sensor sync, URL choice, Device Controls, Improv |
| [HA iOS](https://github.com/home-assistant/ios) | `671ca0f`, 2026-12-25 | Apache-2.0 | retry ordering, App Intents, Control Center, background refresh |
| [HA core](https://github.com/home-assistant/core) `mobile_app`, `bluetooth` | `d0fd095`, 2026-12-25 | Apache-2.0 | the server's real behaviour |
| [openHAB Android](https://github.com/openhab/openhab-android) / [iOS](https://github.com/openhab/openhab-ios) | `1cba4c5` / `8cee6d5`, 2026-12-22 | EPL-2.0 | NFC tags, Tasker, App Intents |
| [Theengs app](https://github.com/theengs/app) | `9ad6eec`, 2026-11-29 | GPL-3.0 | BLE broadcast to MQTT, background scanning |
| [Mobile BLE Proxy](https://github.com/Zen3515/homeassistant-mobile-ble-proxy) | `059262b`, 2026-12-13 | GPL-3.0 | screen-off scanning, GATT ordering |
| [Gadgetbridge](https://codeberg.org/Freeyourgadget/Gadgetbridge) | GitHub mirror, `a0948ee`, **2024-12-22** | AGPL-3.0 | long-lived BLE links, automation intents |
| [WLED Android](https://github.com/Moustachauve/WLED-Android) | `01df44c`, 2026-12-23 | GPL-3.0 | local devices in Device Controls and widgets |

**The rule this gives us:** we are Apache-2.0. Code from the Home Assistant
repositories may be adapted, with their notices kept. The GPL and AGPL apps
are for ideas and observed platform behaviour only: no code, no tables, no
strings. openHAB's EPL is a weak copyleft; treat it the same way.

The Gadgetbridge mirror is two years stale. Check Codeberg before relying on a
detail of it.

## 2. Phase 0: the forwarder can say "sent" when nothing was

Checked by reading our client beside HA core's `mobile_app/webhook.py` and
`webhook/__init__.py`. None of this has been reproduced against a running
server yet, so **step one is a failing test for each**.

| What Home Assistant does | What we do | What the official apps do |
|---|---|---|
| Unknown webhook (e.g. registration lost in a restore): `200`, **empty body**, on purpose | An empty body is "no results", so the flush records a success. A test pins this (`http_ha_api_client_test.dart`, "tolerates an empty webhook response body") | Both read it as "integration gone" when updating the registration |
| Registration deleted: `410` | Generic "returned an error", requeued for ever | Register again |
| `register_sensor` payload fails validation: `200`, empty body | Any 2xx counts, so the sensor is marked registered | n/a |
| Entity disabled by the user: `is_disabled: true` in the reply | Ignored; we keep sending | Android syncs enabled state both ways |
| One state fails validation: `invalid_format` for that sensor | Only `not_registered` is handled | n/a |
| Long-term statistics need a `state_class` | We never send one, though our comments talk about what lands in those statistics | Sent |

Work:

- Model the webhook outcome explicitly: accepted, registration gone, sensor
  rejected, sensor disabled. An empty 200 is never success for
  `register_sensor` or `update_sensor_states`.
- On "registration gone", register again **once** with the stored token, then
  ask the user. Never loop. If they deleted the device on purpose, putting it
  back silently is rude; prefer a prompt on the settings screen.
- Send `state_class: measurement` for numeric readings with a unit. Do not
  guess `total_increasing` from a name: wrong statistics are permanent.
  Counters need the spec to say so.
- Send `entity_category: diagnostic` for battery and signal.
- Retry failed sends on a schedule. Today only the next reading retries, so a
  value read once can wait for ever. Take the *shape* of iOS's
  `SensorUpdateRetry`: 15 s, 1, 2, 5, 15 min, with numbered sends so an old
  failure cannot undo a newer success.
- Keep the `cloudhook_url` that registration returns. We currently log-redact
  it and drop it.

Files: `http_ha_api_client.dart`, `ha_api_client.dart`,
`ha_sensor_forwarder.dart`, `ha_sensor.dart`, `ha_sensor_mapping.dart`. PRs
[#160](https://github.com/liberatedbread/liberatedbread-mobile/pull/160) and
[#161](https://github.com/liberatedbread/liberatedbread-mobile/pull/161) touch
none of them.

## 3. Phase 1: one stream of readings, both transports

Android's `SensorManager` / `SensorUpdater` split is the lesson: producing a
reading, deciding whether to share it, and delivering it are three jobs. Ours
are joined at `decoded_value_widget.dart`, so scrolling a card away stops the
reading, and Wi-Fi devices never report at all.

```
BLE GATT ─┐
BLE adverts ─┤                                   ┌─ Home Assistant webhook
Bluetooth Classic ─┼─► Reading ─► ReadingBus ────┼─ MQTT / ha-plugins (phase 5)
Wi-Fi/LAN ─┘           (device, entity, value,   ├─ local history
                        unit, time, freshness)   └─ widgets, notifications
```

- `Reading` carries a transport-neutral device key. Groups already use
  `ble:` / `net:` prefixes; use the same ones.
- Each sink is best-effort and isolated. A dead server must never slow a
  device screen: the forwarder has this property today, so keep it.
- **Sharing is opt-in per device**, then per entity. Health and location-like
  readings default to off. Today one switch covers everything shown.
- Every reading has an age. Theengs marks stale and missing samples rather
  than repeating the last value; we should show "12 min ago" everywhere.
- Keep `ogiot_…` unique ids for BLE exactly as they are, or existing Home
  Assistant entities are orphaned.

This touches `device_screen.dart` and the network screens, which are moving a
lot. **Land it as a pure refactor when they settle**, BLE first with no
behaviour change, then Wi-Fi as a second PR.

## 4. Phase 2: Bluetooth sensors without connecting

Theengs and Home Assistant's own Bluetooth stack are built around broadcasts.
We already scan continuously and keep `manufacturerData` and `serviceData`,
but use them to *identify* a device; I found no generic path that turns them
into readings.

- **Rust:** `decode_advertisement(spec, advertisement) -> readings`, in the
  spec-driven pipeline, returning the same decoded values as GATT.
- **BTHome v2 first.** One open format covers Shelly BLU, much ESPHome
  hardware and reflashed Xiaomi sensors. Plain frames first; encrypted ones
  (AES-CCM, a published standard) once there is somewhere to enter the key.
- Then RuuviTag and Govee H5075, whose specs record the layouts.
- **Upstream schema work comes first for the generic part.** RuuviTag's
  `payload_formats` gives offsets and scales, but signedness, byte order,
  "invalid" sentinels and *which advertisement record it applies to* are only
  in prose. We need a declared binding from company id or service-data UUID to
  a format, plus typed fields. About 70 BLE specs mention both advertisements
  and `payload_formats`; how many are really broadcast sensors needs counting.
  Add that count to `spec_coverage`.
- **UI:** the scan list shows the live value ("21.4 °C, 48 %"), as Theengs does.

## 5. Phase 3: quick actions

The official apps, openHAB and WLED all put controls outside the app. We
have none. The work already done for groups is most of what is needed.

**Shared layer (Dart):** a saved `QuickAction` = a device or group, plus an
operation by *role* (turn on, set brightness, open), run through `GroupRunner`
/ `NetworkGroupRunner`. Never a raw command name, which keeps the guarantee in
[GROUP_CONTROL_AND_VOICE.md](GROUP_CONTROL_AND_VOICE.md) that locks and
`advanced` commands are out of reach of a bulk action.

**Surfaces, cheapest first:**

| Surface | Learned from | Notes |
|---|---|---|
| Deep link + NFC tag | openHAB, HA | The link names a saved action's id, never a command, so a hostile tag cannot invent one. Ask before the first run |
| iOS App Intents (Siri, Shortcuts), then Control Center | HA iOS, openHAB iOS | HA uses a small set of typed intents (on/off, brightness, temperature, open/close). Copy that shape |
| Android app shortcuts, a few Quick Settings tiles | HA Android | HA declares 40 numbered tile services because tiles are fixed in the manifest. We should ship 3 or 4 |
| Android Device Controls | HA, WLED | Best value on Android. Our entity platforms map onto its toggle, range and thermostat templates |
| Home-screen widgets | all | Last: most native code, and stale state is the hard part. Needs phase 1 |

**What Bluetooth changes:**

- A Wi-Fi action can run in the background. A BLE one may need the app opened,
  particularly on iOS. Declare it per action, and say so when it is made.
- BLE takes seconds, not milliseconds. Surfaces need "connecting…" and an
  honest "out of range", not an optimistic toggle that flips back.
- Actions that reach plugs, heaters, locks and doors ask for an unlocked
  phone. HA has an auth-required flag per control; ours should follow
  `switchesToConfirm`.
- These surfaces start without our UI. Prototype a headless Flutter engine
  calling the group runner **before** committing to any of them; its start-up
  time decides whether Device Controls feel usable.

## 6. Phase 4: Bluetooth links that last (Android)

For people with a spare phone or tablet left near their devices. Off by
default, with a visible notification.

- Foreground service of type **`connectedDevice`**, as Theengs uses. Android
  limits `dataSync` to 6 hours a day; `connectedDevice` is not limited that way.
- With the screen off, Android can suppress unfiltered scans. The proxy app
  scans broadly while the screen is on and switches to exact filters for saved
  devices when it locks. Do the same from `SavedDevice`.
- One owner per link, not one per screen. Gadgetbridge backs off between
  attempts (8 s doubling to 64 s) and, for awkward devices, waits to *hear*
  the device before reconnecting.
- Ordering rules the proxy app learned the hard way, to check against
  `real_ble_service.dart`: never run two service discoveries at once; ask for
  the MTU immediately on connecting; hold other GATT traffic until it answers
  or times out; do not start bonding if already bonded.
- Many devices accept **one** connection. A link we hold blocks the vendor app
  and Home Assistant, so prefer broadcasts, offer "release", and never hold a
  link to a device just because it was opened once.
- WorkManager's 15-minute minimum suits an occasional battery check. It is not
  a live feed.

**iOS:** promise less. Apple requires a declared background mode *and* named
service UUIDs, so passive sensors identified by manufacturer data cannot be
followed in the background. Offer a refresh on opening the app, opportunistic
background refresh as HA iOS does (never a promised interval), and Shortcuts.

## 7. Phase 5: a better Home Assistant connection

**Setup.** Today: type a URL and paste a long-lived token.

- Offer servers found by mDNS; we already recognise `_home-assistant._tcp`.
- **Give a choice of two ways to connect** (decided 2026-12-25): *paste a
  token*, which stays a full option, or *sign in with Home Assistant*. Both
  end with the app holding the same kind of token; see below.
- Hold several addresses (home, remote, cloudhook) and try them in order.
  Follow Android's security rule: a credential goes only to an address that
  belongs to this server, and over plain HTTP only when at home or explicitly
  allowed. On its own Android uses Wi-Fi names to tell "at home", which costs
  a location permission; we can just try the home address first.
- iOS and Android both support several servers. Skip until someone asks, but
  key stored config by server id now so it is not a migration later.

**Signing in, and what our website does.** Home Assistant is the one that
signs the user in. Our site only vouches for the app: the `client_id` is a URL
of ours, and the page there names the address the app may be sent back to.

1. The app opens `<their server>/auth/authorize` in the system browser, with
   our `client_id`, a `state` value and a PKCE challenge.
2. **Their Home Assistant** fetches our page and looks for
   `<link rel="redirect_uri" href="...">` naming the app's own callback.
3. They sign in on their own server, which sends the code straight to the app.
4. The app swaps the code for a session **with their server directly**, asks
   it for a long-lived token (`auth/long_lived_access_token`, over WebSocket),
   stores that where a pasted one goes, then revokes the session.

Everything after step 4 is shared with the pasted-token path, so there is no
refresh logic and only one kind of credential to store.

- **The site never receives a code or a token**, so it holds nothing worth
  stealing. The alternative, where Django completes the sign-in and hands the
  token over, needs the user's server to be reachable from the internet and
  puts house keys through ours. Do not build that.
- That makes the page static. Django can serve it, or the static site can.
  Its URL is permanent once shipped, it must answer within 5 seconds, and the
  link must be in the first 10 kB.
- Their server needs internet access at that moment (the official apps are
  exempt by name; we are not). If it has none, or our page is down, sign-in
  fails: say so and offer the token field. This is why pasting stays.
- Their server's request shows our site its IP address. Mention it in the
  privacy page, and do not log more than needed.
- Another Android app can claim a custom-scheme callback; PKCE makes the code
  useless to it. Check which Home Assistant versions enforce PKCE.
- Say plainly in both paths that a token has the full rights of its user, and
  can be revoked from their Home Assistant profile.

**Device identity.** `mobile_app` puts every entity under *the phone*: its
`device_info` comes from the registration and there is no field for another
device. A kitchen thermometer can never be its own device that way, and two
phones that see it make two copies.

| Route | Own device? | Two-way? | Cost | Verdict |
|---|---|---|---|---|
| `mobile_app` (now) | no | notifications only | done | Keep: needs no broker |
| **MQTT discovery** | yes | yes | needs a broker; we have an MQTT client | Good general route |
| **Our own integration** ([ha-plugins](https://github.com/liberatedbread/ha-plugins)) | yes | possible | needs a new "readings from a phone" input there, and the user to install it | **Strong alternative**, no broker |
| ESPHome proxy emulation | yes, HA decodes | yes | large; protocol and encryption work | Not now |
| HA's planned phone proxy | yes, HA decodes | no | small once it exists | **Wait for it** |

`ha-plugins` was missed in the first version of this plan. It already reads
the same specs and makes real devices, over Home Assistant's own Bluetooth and
network. If it could also accept readings from the app, the token above is all
the app would need, and the same sensor heard by both could be one device. Its
README still says untested and not for production, so neither route is ready
to be the only one.

MQTT discovery is also neutral: openHAB and others read it. Publish state
first, with availability and an expiry so a phone leaving the house does not
freeze a value. Commands are a second, separate opt-in, by role only, and
never locks by default. Derive ids from the device, not the phone. iOS hides
BLE addresses, so two iPhones cannot agree unless the device reports a serial;
say so rather than guess.

**The proxy.** [Roadmap #250](https://github.com/OpenHomeFoundation/roadmap/issues/250),
opened 2026-09-29 and assigned to two people, proposes a passive,
scan-only proxy in the official apps over a new WebSocket command. It is an
open proposal with no date, and the command is not in the core commit read
above. Building ESPHome emulation now risks doing the work twice. Phase 2 and
4 are the hard parts of any proxy and are useful regardless. Revisit when the
command lands.

**Encryption caveat.** Home Assistant's webhook encryption (libsodium) and
ESPHome's (Noise) both use constructions that are widely published but may not
count as standards-body algorithms. AGENTS.md's export-compliance rule applies
before either is merged. TLS avoids the question.

## 8. Smaller things worth taking

- **Android 17 local network permission.** Mandatory at target SDK 37, for
  mDNS, SSDP and plain TCP/UDP alike: our entire Wi-Fi side. Flutter 3.44.8
  targets 36, and Google says *not* to declare it there. Put a test on it, so
  the Flutter upgrade that raises the target fails loudly. HA and WLED already
  handle it.
- **Improv Wi-Fi** (BLE provisioning, open standard): both HA apps have it.
  Setting up ESPHome-family devices would fit our setup screens and join our
  two transports neatly.
- **A user-readable event list.** HA iOS keeps "what happened and why" apart
  from the debug log. Ours would answer "why did my 8 pm action not run?".
- **Home Assistant sending to us.** `mobile_app` has a push channel over
  WebSocket needing no Firebase. It works while we are connected, so it suits
  phase 4, not a phone in a pocket.

## 9. What not to copy

- Phone sensors (steps, location, notifications). The official apps do that,
  and we would inherit the permissions.
- A web dashboard. Our point is native control with no server.
- Watch, car and TV apps, voice assistant, or our own push service.
- Any requirement to have Home Assistant. Every phase except 5 must be useful
  without it.

## 10. Order

| Phase | Depends on | Conflicts with current work? | Size |
|---|---|---|---|
| 0 Forwarder correctness | nothing | No | S |
| 1 Reading stream | screens settling | **Yes**: `device_screen`, codec | M |
| 2 Advertisements | upstream schema, except BTHome | Some: bindings, scan screen | M |
| 3a Quick action + headless prototype | nothing | Little: new files | S |
| 3b Native surfaces | 3a | Little: native, manifests | M each |
| 4 Android background | 1, 2 | Some: BLE service | L |
| 5a HA setup, addresses, sign-in | 0, and a page on our site | No | M |
| 5b Devices in HA: MQTT or `ha-plugins` | 1 | No | M |
| 5c Proxy | HA core | n/a | revisit |

Start with **0 and 3a** while the tree is busy. Hold 1 until it calms, and
send the schema ask upstream in the meantime because it has the longest wait.

**Testing.** Phase 0 goes wrong exactly where a fake is kinder than the
server, so add recorded replies from a real Home Assistant (empty 200, 410,
`not_registered`, `is_disabled`, `invalid_format`) and a hand-run job against
its container. Advertisement decoding gets published test vectors in Rust.
Screen-off scanning and headless start-up need real phones; emulators will not
show the behaviour.

## 11. Decisions wanted

1. **MQTT discovery or our own `ha-plugins` integration first?** MQTT works
   for anyone with a broker, and beyond Home Assistant. The integration needs
   no broker but has to be installed, and is still marked untested. Leaning
   towards the integration, if it is where the project is heading.
2. **Is always-on Bluetooth in scope at all?** It makes this a gateway as well
   as a remote, with the support load that brings. Phases 0 to 3 stand without
   it.
3. ~~Can we host an OAuth client page?~~ Settled 2026-12-25: yes, on our own
   site, as an option beside pasting a token (§7).
